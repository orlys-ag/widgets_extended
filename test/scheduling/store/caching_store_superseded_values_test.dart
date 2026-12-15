/// The values a caching store's reads replace over a series source: a read
/// costs the same expansion whatever is in flight, a superseding change
/// works out none of the value it ends, and a read or a write sent before a
/// replacement still finds what the replaced values set on the ids it
/// compares.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount, occurrencesOverDays;
import 'package:widgets_extended/scheduling/scheduling.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart'
    show debugSupersededReplayCount, debugSupersededValueCount;

import '../zones.dart';
import 'series_source_doubles.dart';

/// CSL9's daily series `d`, titled [title], cancelling [cancelled], naming
/// [zone] where given, and on [rule] from [first] where given, from
/// `weekly`'s first date otherwise.
CalendarSeries<String> d({
  String title = "d",
  Iterable<DateTime> cancelled = const <DateTime>[],
  tz.Location? zone,
  CalendarRecurrenceRule? rule,
  DateTime? first,
}) {
  return weekly(
    id: "d",
    title: title,
    rule: rule ?? CalendarDailyRecurrence(),
    cancelled: cancelled,
    zone: zone,
    first: first,
  );
}

/// CSL9's plain entry under the id of `d`'s occurrence of 2026-12-08, on
/// 2026-12-22.
final CalendarEntry<String> plain = timedEntry(
  "d@2026-12-08",
  ny(2026, 12, 22, 10),
  ny(2026, 12, 22, 11),
);

/// A rule making every seventh day from the first, as [ThrowsPastRule]
/// does, whose `firstDayFrom` throws a [StateError] asked from the day
/// numbered [day] and from no other.
final class ThrowsOnDayRule extends CalendarRecurrenceRule {
  const ThrowsOnDayRule(this.day);

  final int day;

  @override
  int? firstDayFrom(int first, int from) {
    if (from == day) {
      throw StateError("ThrowsOnDayRule asked from its day");
    }
    final asked = from < first ? first : from;
    final offset = (asked - first) % 7;
    return offset == 0 ? asked : asked + 7 - offset;
  }
}

/// A daily rule whose `==` throws a [StateError].
final class ThrowingEqualsDaily extends CalendarRecurrenceRule {
  const ThrowingEqualsDaily();

  @override
  int? firstDayFrom(int first, int day) {
    return day < first ? first : day;
  }

  @override
  bool operator ==(Object other) {
    throw StateError("ThrowingEqualsDaily compared");
  }

  @override
  int get hashCode {
    return 0;
  }
}

/// Asia/Tokyo.
tz.Location get tokyo {
  return tz.getLocation("Asia/Tokyo");
}

/// The ids [store] shows on [day].
List<String> idsOn(CachingCalendarStore<String> store, DateTime day) {
  return <String>[for (final shown in store.entriesOn(day)) shown.id];
}

/// The ids and titles [store] shows on [day].
List<String> titledOn(CachingCalendarStore<String> store, DateTime day) {
  return <String>[
    for (final shown in store.entriesOn(day))
      "${shown.id} ${shown.entry.title}",
  ];
}

/// A store in [zone], New York by default, over a source the test answers
/// by hand.
({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) byHand({
  tz.Location? zone,
}) {
  final source = HeldZonedSeriesSource();
  return (source: source, store: seriesStoreOf(source, zone: zone));
}

/// The reads of [source] still held, in the order they were sent.
List<HeldRead> openReadsOf(HeldZonedSeriesSource source) {
  return <HeldRead>[
    for (final read in heldReadsOf(source))
      if (!read.entries.completer.isCompleted) read,
  ];
}

/// Sends a prefetch of [first] to [last] and answers it with [series] and
/// [entries], then lets the answer run.
Future<void> readOf(
  ({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) one,
  DateTime first,
  DateTime last, {
  List<CalendarSeries<String>> series = const <CalendarSeries<String>>[],
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
}) async {
  final sent = heldReadsOf(one.source).length;
  one.store.prefetch(first, last);
  expect(heldReadsOf(one.source), hasLength(sent + 1));
  lastRead(one.source).answer(series: series, entries: entries);
  await settle();
}

/// Changes [one]'s store to [zone] with its re-reads failing within the
/// call.
void zoneOffline(
  ({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) one,
  tz.Location zone,
) {
  one.source.readErrorOf = (read) {
    return StateError("offline");
  };
  one.store.zone = zone;
  one.source.readErrorOf = (read) {
    return null;
  };
}

/// R3 (g)'s series `x`, naming New York, weekly from 2026-12-12 at 23:30
/// for 90 minutes, titled [title], on [ThrowsPastRule] of [lastDay].
CalendarSeries<String> xOf(
  String title,
  DateTime lastDay, {
  Iterable<DateTime> cancelled = const <DateTime>[],
}) {
  return weekly(
    id: "x",
    first: date(2026, 12, 12),
    hour: 23,
    minute: 30,
    lengthMinutes: 90,
    title: title,
    rule: ThrowsPastRule(CalendarDates.dayNumber(lastDay)),
    cancelled: cancelled,
  );
}

/// R3 (g)'s store in Los Angeles, holding `x` titled "A" read on
/// 2026-12-12 to 2026-12-19, then changed to New York with its re-reads
/// failing, so 2026-12-12 and 2026-12-20, New York, are open and unread.
Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
storeOfX() async {
  final one = byHand(zone: losAngeles);
  await readOf(
    one,
    date(2026, 12, 12),
    date(2026, 12, 19),
    series: <CalendarSeries<String>>[xOf("A", date(2030, 1, 1))],
  );
  zoneOffline(one, newYork);
  expect(one.store.isRead(date(2026, 12, 12)), isFalse);
  expect(one.store.isRead(date(2026, 12, 13)), isTrue);
  return one;
}

/// R10's store: [storeOfX]'s, then a read of 2026-11-01 to 2026-11-07
/// answering `x` titled "G" on [ThrowsPastRule] of 2026-12-13, owed over
/// blocks 649 and 650, then changed to Los Angeles with nothing in flight,
/// its re-reads held, or failing within the call where [offline].
Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
storeCarryingG({bool offline = false}) async {
  final one = await storeOfX();
  await readOf(
    one,
    date(2026, 11, 1),
    date(2026, 11, 7),
    series: <CalendarSeries<String>>[xOf("G", date(2026, 12, 13))],
  );
  expect(openReadsOf(one.source), isEmpty);
  if (offline) {
    zoneOffline(one, losAngeles);
  } else {
    one.store.zone = losAngeles;
    expect(openReadsOf(one.source), isNotEmpty);
  }
  return one;
}

/// The rules of [UnrestrictedEditPolicy] in all-day hours on a slot of 15
/// minutes, at 2026-12-20 12:00 New York, today 2026-12-20, over a horizon
/// of one day.
CalendarSeriesRules<String> get rulesOfDecember20 {
  return CalendarSeriesRules<String>(
    editRules: CalendarEditRules<String>(
      policy: const UnrestrictedEditPolicy<String>(),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    ),
    now: CalendarNow(time: ny(2026, 12, 20, 12), today: date(2026, 12, 20)),
    horizonDays: 1,
  );
}

/// The base commit's digest of each CSV4 seed's transcript, seeds 0 to 49.
const List<int> csv4BaseDigests = <int>[
  0x38275195,
  0xd369fba5,
  0xe0271dab,
  0x7ad942c4,
  0xfbe17994,
  0x1b1f369f,
  0x6dbb7408,
  0x11f8f4c6,
  0x0e49181e,
  0xe1a72941,
  0x246e4293,
  0x736d5955,
  0xf1d9a2de,
  0xe2dcbf81,
  0x34b759f4,
  0x4bac8a56,
  0x7c443940,
  0x356c672e,
  0x4006d53e,
  0x71528bfc,
  0x22a3da71,
  0x0dd0429e,
  0x1200daca,
  0xb4344e96,
  0x8c32c6cd,
  0xf12266e0,
  0xf14ff09c,
  0xc253825b,
  0xc36c4184,
  0x40ec0514,
  0x89eee73c,
  0x2e31a968,
  0x37192c7e,
  0xc5197abe,
  0x090ad021,
  0x0db6d0cd,
  0x35d39892,
  0x0ef714f6,
  0xaeca75cd,
  0x656eea92,
  0x4796d04c,
  0xee623670,
  0xf652d7a5,
  0xb471faac,
  0x21cddcb2,
  0x6677fde8,
  0xeac929a8,
  0xbdad140b,
  0x747af1ea,
  0x4e037cc5,
];

/// The base commit's digest of each CSV8 seed's transcript, seeds 0 to 49.
const List<int> csv8BaseDigests = <int>[
  0x3c70d9b0,
  0x8b297d93,
  0x90bdc80b,
  0x67c7dbaa,
  0x2ecb0ac3,
  0x4ca5fe01,
  0x77d2b251,
  0xf6da952f,
  0x2758b008,
  0x05874f6b,
  0x18f9d118,
  0x19148d54,
  0x29027c41,
  0xe886ccd6,
  0x5c70914a,
  0x9a547feb,
  0xa4986da8,
  0x1ce82681,
  0xbc48cda1,
  0xa2ea091a,
  0x1be8544a,
  0xe7f645dd,
  0x51c121b4,
  0x91a86227,
  0xfee75cf8,
  0x2e4f3127,
  0x969e1621,
  0x35dc8a00,
  0xc3ee8b4d,
  0x3b01b3f5,
  0x4043b9d3,
  0xb2aff049,
  0x6295a8ef,
  0x983d0cd7,
  0x1759934e,
  0x430463de,
  0xa6b1c4a6,
  0xc12cfcc0,
  0x51ebfbea,
  0xefbd6180,
  0x226c0657,
  0x010bfc78,
  0xd9da4520,
  0x2d5bbd71,
  0x5cf1a9c0,
  0x222c3489,
  0x18ec5699,
  0x0c6b60f6,
  0xe3cb69d6,
  0x67529678,
];

/// The base commit's rise of `debugOccurrenceBuildCount` across CSV6's
/// dropping read in the owing store, less the other store's, by the days
/// held.
const Map<int, int> csv6BaseExtras = <int, int>{60: 60, 600: 600, 1800: 1800};

/// The 32-bit FNV-1a hash of [transcript]'s UTF-16 code units.
int transcriptDigest(String transcript) {
  var hash = 0x811c9dc5;
  for (final unit in transcript.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// [entry] in a transcript: its id, title and payload, and its instants as
/// microseconds since the epoch, or "null".
String _transcribed(CalendarEntry<String>? entry) {
  if (entry == null) {
    return "null";
  }
  return "${entry.id} ${entry.title} ${entry.payload} "
      "${entry.start.microsecondsSinceEpoch}"
      "..${entry.end.microsecondsSinceEpoch}";
}

/// One series of a seeded script's source, which answers a new value of it
/// on each read.
final class _ScriptSeries {
  _ScriptSeries(this.id, this.hour, this.minute, this.first, this.weekdays);

  final String id;
  final int hour;
  final int minute;
  final DateTime first;
  final List<List<int>> weekdays;
  bool present = true;
  bool daily = true;
  int title = 0;
  int? cancelled;
  int days = 0;

  /// A new value of the series: a new [OpaqueDaily], or a weekday rule
  /// whose first set holds [first]'s weekday.
  CalendarSeries<String> value() {
    final cancel = cancelled;
    final rule = daily
        // ignore: prefer_const_constructors
        ? OpaqueDaily()
        : CalendarWeeklyRecurrence(
            weekdays: CalendarWeekdaySet.of(weekdays[days]),
          );
    return weekly(
      id: id,
      hour: hour,
      minute: minute,
      first: first,
      title: "$id ${"ABC"[title]}",
      rule: rule,
      cancelled: <DateTime>[
        if (cancel != null && rule.firstDayFrom(
              CalendarDates.dayNumber(first),
              cancel,
            ) == cancel)
          dayOf(cancel),
      ],
    );
  }

  /// Changes one of the series' fields at random.
  void mutate(math.Random rng, int firstDay, int lastDay) {
    switch (rng.nextInt(4)) {
      case 0:
        title = (title + 1) % 3;
      case 1:
        cancelled = cancelled == null
            ? firstDay + 1 + rng.nextInt(lastDay - firstDay)
            : null;
      case 2:
        daily = !daily;
      default:
        days = (days + 1) % weekdays.length;
    }
  }
}

/// A seeded script over one store, writing a transcript of what derives
/// nothing at each step, and of what each step that reads reads, then of
/// the store's state once every held call is answered: each instant as
/// microseconds since the epoch and each day as its day number, so it
/// holds nothing of the device's zone.
abstract base class _Transcribed {
  _Transcribed(this.seed, this.series) : rng = math.Random(seed) {
    store = CachingCalendarStore<String>.zoned(
      dataSource: source,
      zone: newYork,
      changes: changes.stream,
    );
    store
      ..addListener(() {
        log.writeln("notified");
      })
      ..addStaleDaysListener((days) {
        final first = days.first;
        final last = days.last;
        log.writeln(
          first == null || last == null
              ? "stale all"
              : "stale ${CalendarDates.dayNumber(first)} "
                    "${CalendarDates.dayNumber(last)}",
        );
      });
  }

  final int seed;
  final math.Random rng;
  final List<_ScriptSeries> series;
  final int firstDay = CalendarDates.dayNumber(date(2026, 11, 29));
  final int lastDay = CalendarDates.dayNumber(date(2027, 3, 7));
  final Map<String, CalendarEntry<String>> plainEntries =
      <String, CalendarEntry<String>>{};
  final Set<String> answeredIds = <String>{};
  final HeldZonedSeriesSource source = HeldZonedSeriesSource();
  final StreamController<CalendarSourceChange<String>> changes =
      StreamController<CalendarSourceChange<String>>.broadcast(sync: true);
  late final CachingCalendarStore<String> store;
  final StringBuffer log = StringBuffer();
  final List<
    ({List<CalendarEntry<String>> entries, List<CalendarSeries<String>> series})
  >
  answers =
      <
        ({
          List<CalendarEntry<String>> entries,
          List<CalendarSeries<String>> series,
        })
      >[];
  final Set<int> answeredReads = <int>{};
  final List<
    ({Completer<CalendarEntry<String>> call, CalendarEntry<String> entry})
  >
  heldWrites =
      <({Completer<CalendarEntry<String>> call, CalendarEntry<String> entry})>[];

  /// Whether a read's answer holds [entry]: it lies on the read's days.
  bool holds(CalendarZonedRead read, CalendarEntry<String> entry) {
    final from = CalendarDates.dateOfDayNumber(
      CalendarDates.dayNumber(read.first),
      zone: read.zone,
    );
    final to = CalendarDates.dateOfDayNumber(
      CalendarDates.dayNumber(read.last) + 1,
      zone: read.zone,
    );
    return entry.start.isBefore(to) && entry.end.isAfter(from);
  }

  /// What the source answers a read sent now.
  ({List<CalendarEntry<String>> entries, List<CalendarSeries<String>> series})
  answerOf(CalendarZonedRead read);

  /// One step of the script.
  void step();

  /// Sends a held prefetch of a week from 2026-11-29 to 2027-03-07.
  void prefetchWeek() {
    final first = firstDay + rng.nextInt(lastDay - firstDay - 6);
    log.writeln("prefetch $first ${first + 6}");
    store.prefetch(dayOf(first), dayOf(first + 6));
  }

  /// The reads sent and not yet answered.
  List<int> openReads() {
    return <int>[
      for (var i = 0; i < answers.length; i++)
        if (!answeredReads.contains(i)) i,
    ];
  }

  /// Answers the read sent [i]th with the answer computed at its send.
  void answerRead(int i) {
    answeredReads.add(i);
    log.writeln("answer read $i");
    heldReadsOf(source)[i].answer(
      entries: answers[i].entries,
      series: answers[i].series,
    );
  }

  /// Reads a week from 2026-11-29 to 2027-03-07 with `entriesBetween`,
  /// writing what it shows.
  void hostRead() {
    final first = firstDay + rng.nextInt(lastDay - firstDay - 6);
    log.writeln("host read $first ${first + 6}");
    for (final shown in store.entriesBetween(dayOf(first), dayOf(first + 6))) {
      log.writeln("  ${_transcribed(shown.entry)} pending ${shown.pending}");
    }
  }

  /// Notes each read sent since the last call, with the source's answer to
  /// it computed now.
  void noteReadsSent() {
    final reads = heldReadsOf(source);
    for (var i = answers.length; i < reads.length; i++) {
      final read = reads[i].read;
      log.writeln(
        "read sent $i ${read.zone.name} "
        "${CalendarDates.dayNumber(read.first)} "
        "${CalendarDates.dayNumber(read.last)} "
        "series ${reads[i].series != null}",
      );
      answers.add(answerOf(read));
    }
  }

  /// Answers every held write.
  void answerHeldWrites() {
    for (var i = 0; i < heldWrites.length; i++) {
      final held = heldWrites[i];
      if (!held.call.isCompleted) {
        log.writeln("answer held write $i");
        plainEntries[held.entry.id!] = held.entry;
        held.call.complete(held.entry);
      }
    }
  }

  /// Writes the store's state: what it shows on each day from 2026-11-29 to
  /// 2027-03-07, its entry and pending mark of each id answered or shown,
  /// its records, its stale days and what `visitEntries` visits over those
  /// days, as a set.
  void finalState() {
    log.writeln("final");
    final ids = <String>{...answeredIds, ...plainEntries.keys};
    for (var day = firstDay; day <= lastDay; day++) {
      log.writeln("entriesOn $day");
      for (final shown in store.entriesOn(dayOf(day))) {
        ids.add(shown.id);
        log.writeln("  ${_transcribed(shown.entry)} pending ${shown.pending}");
      }
    }
    for (final id in ids.toList()..sort()) {
      log.writeln(
        "storedEntry $id ${_transcribed(store.storedEntry(id))} "
        "isPending ${store.isPending(id)}",
      );
    }
    for (final one in series) {
      final value = store.storedSeries(one.id);
      log.writeln("storedSeries ${one.id} ${value?.title} $value");
    }
    for (var day = firstDay; day <= lastDay; day++) {
      log.writeln("isStale $day ${store.isStale(dayOf(day))}");
    }
    final zone = store.zone!;
    final visited = <String>[];
    store.visitEntries(
      tz.TZDateTime(zone, 2026, 11, 29),
      tz.TZDateTime(zone, 2027, 3, 8),
      (entry) {
        visited.add(_transcribed(entry));
        return false;
      },
    );
    visited.sort();
    log.writeln("visitEntries");
    for (final one in visited) {
      log.writeln("  $one");
    }
  }

  /// Runs [steps] steps, answers every held call and writes the final
  /// state, answering the transcript.
  Future<String> run(int steps) async {
    try {
      for (var at = 0; at < steps; at++) {
        log.writeln("step $at");
        step();
        await settle();
        noteReadsSent();
      }
      log.writeln("answering every held call");
      while (true) {
        final open = openReads();
        if (open.isEmpty) {
          break;
        }
        for (final i in open) {
          answerRead(i);
        }
        answerHeldWrites();
        await settle();
        noteReadsSent();
      }
      answerHeldWrites();
      await settle();
      noteReadsSent();
      finalState();
      return log.toString();
    } finally {
      store.dispose();
      unawaited(changes.close());
    }
  }
}

/// CSV4's script: three series from 2026-11-29, plain entries named as
/// occurrences of their dates before then, held prefetches, answers, host
/// reads, held and answered updates of the plain entries, announced puts
/// and removals, and zone changes between New York and Los Angeles.
final class _Csv4 extends _Transcribed {
  _Csv4(int seed)
    : super(seed, <_ScriptSeries>[
        for (final (id, hour, minute) in <(String, int, int)>[
          ("s0", 9, 0),
          ("s1", 1, 30),
          ("s2", 23, 30),
        ])
          _ScriptSeries(id, hour, minute, date(2026, 11, 29), <List<int>>[
            <int>[6, 1, 3],
            <int>[6, 2, 4],
          ]),
      ]) {
    final before = CalendarDates.dayNumber(date(2026, 11, 1));
    for (var i = 0; i < 6; i++) {
      final seriesId = "s${i % 3}";
      final named = before + rng.nextInt(firstDay - before);
      final on = firstDay + rng.nextInt(lastDay - firstDay + 1);
      final id = "$seriesId@${CalendarDates.isoDate(dayOf(named))}";
      final day = dayOf(on);
      plainEntries[id] = timedEntry(
        id,
        ny(day.year, day.month, day.day, 10),
        ny(day.year, day.month, day.day, 11),
      );
    }
  }

  tz.Location zone = newYork;
  int writes = 0;

  @override
  ({List<CalendarEntry<String>> entries, List<CalendarSeries<String>> series})
  answerOf(CalendarZonedRead read) {
    final first = CalendarDates.dayNumber(read.first);
    final last = CalendarDates.dayNumber(read.last);
    final answered = <CalendarSeries<String>>[];
    for (final one in series) {
      if (!one.present) {
        continue;
      }
      if (rng.nextDouble() < 0.25) {
        one.mutate(rng, firstDay, lastDay);
      }
      final value = one.value();
      if (value.occurrencesBetween(dayOf(first - 2), dayOf(last + 2)).any((
        occurrence,
      ) {
        return holds(read, occurrence);
      })) {
        answered.add(value);
      }
    }
    final entries = <CalendarEntry<String>>[
      for (final entry in plainEntries.values)
        if (holds(read, entry)) entry,
    ];
    answeredIds.addAll(<String>[for (final entry in entries) entry.id!]);
    return (entries: entries, series: answered);
  }

  /// Updates a plain entry the store holds, held or answered within the
  /// call, moving it to another day at times.
  void write() {
    final candidates = <String>[
      for (final id in plainEntries.keys.toList()..sort())
        if (store.storedEntry(id) case final stored?
            when stored.occurrenceKey == null)
          id,
    ];
    if (candidates.isEmpty) {
      log.writeln("write none");
      return;
    }
    final id = candidates[rng.nextInt(candidates.length)];
    final held = rng.nextBool();
    final stored = store.storedEntry(id)!;
    final moves = rng.nextBool();
    final day = dayOf(firstDay + rng.nextInt(lastDay - firstDay + 1));
    final entry = stored.copyWith(
      title: "p${++writes}",
      start: moves
          ? tz.TZDateTime.from(ny(day.year, day.month, day.day, 10), zone)
          : null,
      end: moves
          ? tz.TZDateTime.from(ny(day.year, day.month, day.day, 11), zone)
          : null,
    );
    final index = writes;
    log.writeln("write $index ${held ? "held" : "answered"} ${_transcribed(entry)}");
    source.holdsWrites = held;
    final heldBefore = source.heldWrites.length;
    final sentBefore = source.replaced.length;
    store.update(entry).then(
      (value) {
        log.writeln("write $index value ${_transcribed(value)}");
      },
      onError: (Object error) {
        log.writeln("write $index error ${error.runtimeType}: $error");
      },
    );
    if (source.heldWrites.length > heldBefore) {
      heldWrites.add((
        call: source.heldWrites.last,
        entry: source.replaced.last,
      ));
    } else if (source.replaced.length > sentBefore) {
      plainEntries[id] = source.replaced.last;
    }
    source.holdsWrites = false;
  }

  /// Announces a put of a new value of a series, or its removal.
  void putOrRemove() {
    final one = series[rng.nextInt(series.length)];
    if (one.present && rng.nextDouble() < 0.3) {
      one.present = false;
      log.writeln("removed ${one.id}");
      changes.add(CalendarSeriesRemoved<String>(one.id));
      return;
    }
    one.present = true;
    one.mutate(rng, firstDay, lastDay);
    final value = one.value();
    log.writeln("put ${value.title} $value");
    changes.add(CalendarSeriesPut<String>(value));
  }

  /// Changes the zone between New York and Los Angeles.
  void changeZone() {
    zone = zone == newYork ? losAngeles : newYork;
    log.writeln("zone ${zone.name}");
    store.zone = zone;
  }

  @override
  void step() {
    final r = rng.nextDouble();
    final open = openReads();
    if (r < 0.25 || (r < 0.5 && open.isEmpty)) {
      prefetchWeek();
    } else if (r < 0.5) {
      answerRead(open[rng.nextInt(open.length)]);
    } else if (r < 0.65) {
      hostRead();
    } else if (r < 0.8) {
      write();
    } else if (r < 0.92) {
      putOrRemove();
    } else {
      changeZone();
    }
  }
}

/// CSV8's script: three series from 2026-10-11, a Sunday, which a rule
/// making Sundays can start on, each read answering all
/// three, a first read of 2026-11-01 to 2026-11-07, then held prefetches,
/// answers and host reads of the weeks from 2026-11-29 to 2027-03-07, with
/// one plain entry `s0@2026-11-03` on 2026-12-02 that each answer covering
/// that day holds or leaves out at random. Each answer gives each series a
/// new [OpaqueDaily] or its rule making Sundays at random, the next title,
/// and cancels or restores a random date at times; the weeks prefetched and
/// read run from Sunday to Saturday.
final class _Csv8 extends _Transcribed {
  _Csv8(int seed)
    : super(seed, <_ScriptSeries>[
        for (final (id, hour, minute) in <(String, int, int)>[
          ("s0", 9, 0),
          ("s1", 1, 30),
          ("s2", 23, 30),
        ])
          _ScriptSeries(id, hour, minute, date(2026, 10, 11), <List<int>>[
            <int>[6],
          ]),
      ]) {
    plainEntries["s0@2026-11-03"] = timedEntry(
      "s0@2026-11-03",
      ny(2026, 12, 2, 10),
      ny(2026, 12, 2, 11),
    );
  }

  bool started = false;

  @override
  ({List<CalendarEntry<String>> entries, List<CalendarSeries<String>> series})
  answerOf(CalendarZonedRead read) {
    final answered = <CalendarSeries<String>>[];
    for (final one in series) {
      one
        ..daily = rng.nextBool()
        ..title = (one.title + 1) % 3;
      if (rng.nextDouble() < 0.25) {
        one.cancelled = one.cancelled == null
            ? firstDay + 1 + rng.nextInt(lastDay - firstDay)
            : null;
      }
      answered.add(one.value());
    }
    final entries = <CalendarEntry<String>>[
      for (final entry in plainEntries.values)
        if (holds(read, entry) && rng.nextBool()) entry,
    ];
    answeredIds.addAll(<String>[for (final entry in entries) entry.id!]);
    return (entries: entries, series: answered);
  }

  @override
  void step() {
    if (!started) {
      started = true;
      log.writeln("prefetch block 648");
      store.prefetch(date(2026, 11, 1), date(2026, 11, 7));
      return;
    }
    if (answers.length == 1 && openReads().isNotEmpty) {
      answerRead(0);
      return;
    }
    final r = rng.nextDouble();
    final open = openReads();
    final week = firstDay + 7 * rng.nextInt((lastDay - firstDay + 1) ~/ 7);
    if (r < 0.4 || open.isEmpty) {
      log.writeln("prefetch $week ${week + 6}");
      store.prefetch(dayOf(week), dayOf(week + 6));
    } else if (r < 0.8) {
      answerRead(open[rng.nextInt(open.length)]);
    } else {
      log.writeln("host read $week ${week + 6}");
      for (final shown in store.entriesBetween(dayOf(week), dayOf(week + 6))) {
        log.writeln("  ${_transcribed(shown.entry)} pending ${shown.pending}");
      }
    }
  }
}

/// Runs [script] over seeds 0 to 49 at 30 steps, and, run with
/// `--dart-define=CSV4_RECORD=true`, prints the digests named [name] in
/// place of comparing them with [base].
Future<void> _expectDigests(
  String name,
  _Transcribed Function(int seed) script,
  List<int> base,
) async {
  _Transcribed? current;
  final onError = FlutterError.onError;
  FlutterError.onError = (details) {
    current?.log.writeln(
      "error reported ${details.exception.runtimeType}: ${details.exception}",
    );
  };
  addTearDown(() {
    FlutterError.onError = onError;
  });
  final digests = <int>[];
  for (var seed = 0; seed < 50; seed++) {
    final one = script(seed);
    current = one;
    digests.add(transcriptDigest(await one.run(30)));
    current = null;
  }
  if (const bool.fromEnvironment("CSV4_RECORD")) {
    // ignore: avoid_print
    print(
      "$name digests: <int>[${<String>[for (final digest in digests) "0x${digest.toRadixString(16).padLeft(8, "0")}"].join(", ")}]",
    );
    return;
  }
  expect(digests, base);
}

/// A store of CSV5 in New York over a source answered by hand, with an
/// announcements stream, and the errors reported within its [run].
final class _Csv5Store {
  _Csv5Store() {
    addTearDown(changes.close);
  }

  /// The list a report goes to: the running store's, and [stray] outside
  /// every [run].
  static List<Object>? reporting;

  /// The reports made outside every [run], which each test requires empty.
  static List<Object> stray = <Object>[];

  final HeldZonedSeriesSource source = HeldZonedSeriesSource();
  final StreamController<CalendarSourceChange<String>> changes =
      StreamController<CalendarSourceChange<String>>.broadcast(sync: true);
  late final CachingCalendarStore<String> store = seriesStoreOf(
    source,
    changes: changes.stream,
  );
  final List<Object> errors = <Object>[];

  /// Runs [body] and lets what it sent run, its reports going to [errors].
  Future<void> run(void Function() body) async {
    reporting = errors;
    try {
      body();
      await settle();
    } finally {
      reporting = null;
    }
  }

  /// The held reads of [source], in the order they were sent.
  List<HeldRead> get reads {
    return heldReadsOf(source);
  }
}

void main() {
  ensureZones();

  group("R1 CSV1 a call in flight adds nothing to a read's cost", () {
    for (final held in <String>["read", "create", "series write"]) {
      test("with a $held held", () async {
        final late = TenSeries(freshRules: true);
        final reference = TenSeries(freshRules: true);
        final lateStore = late.held();
        final referenceStore = reference.held();
        final n = timedEntry("n", ny(2027, 1, 13, 10), ny(2027, 1, 13, 11));
        final x = weekly(
          id: "x",
          first: date(2027, 1, 14),
          rule: CalendarDailyRecurrence(),
          ending: CalendarRecurrenceEnd.afterCount(1),
        );
        Future<Object?>? write;
        switch (held) {
          case "read":
            late.source.answersNow = false;
            lateStore.prefetch(date(2028, 1, 3), date(2028, 1, 3));
            late.source.answersNow = true;
          case "create":
            late.source.holdsWrites = true;
            write = lateStore.create(
              timedEntry(null, ny(2027, 1, 13, 10), ny(2027, 1, 13, 11)),
            );
          default:
            late.source.holdsSeriesWrites = true;
            write = lateStore.createSeries(
              x,
              rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
            );
        }
        await settle();
        switch (held) {
          case "read":
            expect(<int>[
              for (final read in heldReadsOf(late.source)) read.first,
            ], <int>[CalendarDates.dayNumber(date(2028, 1, 3))]);
          case "create":
            expect(late.source.heldWrites, hasLength(1));
          default:
            expect(late.source.heldSeriesWrites, hasLength(1));
        }
        final lateRises = <int>[];
        final referenceRises = <int>[];
        for (var i = 0; i < 300; i++) {
          final day = dayOf(block651 + 1 + i);
          var before = debugOccurrenceBuildCount;
          lateStore.prefetch(day, day);
          lateRises.add(debugOccurrenceBuildCount - before);
          before = debugOccurrenceBuildCount;
          referenceStore.prefetch(day, day);
          referenceRises.add(debugOccurrenceBuildCount - before);
        }
        switch (held) {
          case "read":
            heldReadsOf(late.source).single.answer(series: late.answered);
          case "create":
            late.source.heldWrites.single.complete(n);
          default:
            late.source.heldSeriesWrites.single.complete(
              late.source.seriesWrites.single,
            );
        }
        await settle();
        await write;
        for (var i = 0; i < 10; i++) {
          expect(lateStore.storedSeries("s$i"), late.answered[i]);
        }
        expect(
          lateStore.storedEntry("s0@2027-01-15"),
          late.answered[0].occurrenceOn(date(2027, 1, 15))!.onClockOf(newYork),
        );
        switch (held) {
          case "create":
            expect(lateStore.storedEntry("n"), n);
          case "series write":
            expect(
              lateStore.storedSeries("x"),
              late.source.seriesWrites.single.series.single,
            );
        }
        for (final day in <int>[
          for (var day = block651 - 60; day <= block651 + 300; day++) day,
          if (held == "read") CalendarDates.dayNumber(date(2028, 1, 3)),
        ]) {
          final iso = CalendarDates.isoDate(dayOf(day));
          expect(
            <String>{
              for (final shown in lateStore.entriesOn(dayOf(day)))
                "${shown.id} ${shown.entry.title} ${shown.entry.payload}",
            },
            <String>{
              for (var i = 0; i < 10; i++) "s$i@$iso s$i 0",
              if (held == "create" && iso == "2027-01-13") "n n n",
              if (held == "series write" && iso == "2027-01-14")
                "x@2027-01-14 x x",
            },
            reason: iso,
          );
        }
        final reads = <int>[
          for (var i = 0; i < 10; i++) i,
          for (var i = 100; i < 110; i++) i,
          for (var i = 290; i < 300; i++) i,
        ];
        expect(
          <int>[for (final i in reads) lateRises[i]],
          <int>[for (final i in reads) referenceRises[i]],
        );
      });
    }
  });

  group("R2 CSV2 a superseding change works out nothing with nothing in "
      "flight", () {
    /// The rise of [debugOccurrenceBuildCount] across [change].
    int riseOf(void Function() change) {
      final before = debugOccurrenceBuildCount;
      change();
      return debugOccurrenceBuildCount - before;
    }

    /// The ids and payloads [store] shows on each of the [n] days before
    /// block 651 and on block 651's first day, and the titles of those of
    /// the series `s0` where [s0Only], or of every one.
    List<String> shownOver(
      CachingCalendarStore<String> store,
      int n, {
      bool titles = false,
      bool s0Only = true,
    }) {
      return <String>[
        for (var day = block651 - n; day <= block651; day++)
          for (final shown in store.entriesOn(dayOf(day)))
            "${shown.id} ${shown.entry.payload}"
                "${titles && (!s0Only || shown.id.startsWith("s0@")) ? " ${shown.entry.title}" : ""}",
      ];
    }

    for (final change in <String>["removal", "put", "answer", "zone"]) {
      test("a $change", () async {
        final extras = <int>[];
        for (final n in <int>[60, 600, 1800]) {
          final owingChanges =
              StreamController<CalendarSourceChange<String>>.broadcast(
                sync: true,
              );
          final otherChanges =
              StreamController<CalendarSourceChange<String>>.broadcast(
                sync: true,
              );
          addTearDown(owingChanges.close);
          addTearDown(otherChanges.close);
          final owing = change == "zone"
              ? TenSeries(freshRules: true)
              : TenSeries(freshRules: true, keptFrom: 3);
          final other = TenSeries(freshRules: true, keptFrom: 2);
          final owingStore = owing.held(n, owingChanges.stream);
          final otherStore = other.held(n, otherChanges.stream);
          int across(
            TenSeries ten,
            CachingCalendarStore<String> store,
            StreamController<CalendarSourceChange<String>> changes,
          ) {
            switch (change) {
              case "removal":
                return riseOf(() {
                  changes.add(const CalendarSeriesRemoved<String>("s0"));
                });
              case "put":
                return riseOf(() {
                  changes.add(
                    CalendarSeriesPut<String>(
                      weekly(
                        id: "s0",
                        first: date(2020, 1, 1),
                        title: "P",
                        // ignore: prefer_const_constructors
                        rule: OpaqueDaily(),
                      ).copyWith(payload: "0"),
                    ),
                  );
                });
              case "answer":
                final stored = store.storedEntry("s0@2027-01-14")!;
                return riseOf(() {
                  unawaited(
                    store.updateOccurrences(
                      CalendarOccurrenceEdit<String>(
                        entry: stored.copyWith(title: "W"),
                        scope: CalendarEditScope.all,
                      ),
                      rulesOfDecember20,
                    ),
                  );
                });
              default:
                if (identical(ten, owing)) {
                  ten.title = "Z";
                }
                return riseOf(() {
                  store.zone = losAngeles;
                });
            }
          }

          final owingRise = across(owing, owingStore, owingChanges);
          final otherRise = across(other, otherStore, otherChanges);
          await settle();
          extras.add(owingRise - otherRise);
          if (change == "zone") {
            final shown = <String>[
              for (var day = block651 - n - 1; day <= block651; day++)
                for (final one in owingStore.entriesOn(dayOf(day)))
                  one.entry.title,
            ];
            expect(shown, isNotEmpty, reason: "$n");
            expect(shown, everyElement("Z"), reason: "$n");
            expect(
              <String>[
                for (var day = block651 - n - 1; day <= block651; day++)
                  for (final one in owingStore.entriesOn(dayOf(day)))
                    "${one.id} ${one.entry.payload}",
              ],
              <String>[
                for (var day = block651 - n - 1; day <= block651; day++)
                  for (final one in otherStore.entriesOn(dayOf(day)))
                    "${one.id} ${one.entry.payload}",
              ],
              reason: "$n",
            );
            continue;
          }
          expect(
            shownOver(owingStore, n, titles: true),
            shownOver(otherStore, n, titles: true),
            reason: "$n",
          );
          final titles = <String>{
            for (var day = block651 - n; day <= block651; day++)
              for (final one in owingStore.entriesOn(dayOf(day)))
                if (one.id.startsWith("s0@")) one.entry.title,
          };
          switch (change) {
            case "removal":
              expect(titles, isEmpty, reason: "$n");
            case "put":
              expect(titles, <String>{"P"}, reason: "$n");
            default:
              expect(titles, <String>{"W"}, reason: "$n");
          }
        }
        expect(extras, <int>[extras.first, extras.first, extras.first]);
      }, skip: true);
    }
  });

  test("R5 a replaced value reports no throw while an earlier call is in "
      "flight", () async {
    final errors = recordReportedErrors();
    var series = standup;
    final source = scripted(() {
      return <CalendarSeries<String>>[series];
    });
    final store = seriesStoreOf(source)
      ..show(date(2027, 1, 18), date(2027, 1, 24))
      ..prefetch(date(2027, 1, 25), date(2027, 1, 31))
      ..prefetch(date(2026, 12, 7), date(2026, 12, 13));
    await settle();
    source.answersNow = false;
    store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
    source.answersNow = true;
    expect(heldReadsOf(source), hasLength(1));
    series = weekly(
      title: "V1",
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2027, 1, 1))),
    );
    var reads = source.readsNow.length;
    store.prefetch(date(2026, 11, 16), date(2026, 11, 22));
    await settle();
    expect(errors, isEmpty);
    expect(store.isStale(date(2027, 1, 25)), isFalse);
    expect(source.readsNow, hasLength(reads + 1));
    series = weekly(title: "V2");
    reads = source.readsNow.length;
    store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
    expect(titledOn(store, date(2027, 1, 18)), <String>[
      "standup@2027-01-18 V2",
    ]);
    await settle();
    expect(errors, isEmpty);
    expect(store.isStale(date(2027, 1, 25)), isFalse);
    expect(source.readsNow, hasLength(reads + 1));
  });

  group("R6 a plain entry under a replaced value's id stays shown", () {
    for (final held in <String>["a read", "an update"]) {
      test("with $held held", () async {
        final source = HeldZonedSeriesSource();
        final store = seriesStoreOf(source);
        final p = timedEntry(
          "d@2026-12-08",
          ny(2026, 12, 9, 10),
          ny(2026, 12, 9, 11),
        );
        store.prefetch(date(2026, 12, 7), date(2026, 12, 13));
        lastRead(source).answer(
          entries: <CalendarEntry<String>>[p],
          series: <CalendarSeries<String>>[
            d(cancelled: <DateTime>[date(2026, 12, 8)]),
          ],
        );
        await settle();
        Future<CalendarEntry<String>>? update;
        if (held == "a read") {
          store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
        } else {
          source.holdsWrites = true;
          update = store.update(p.copyWith(title: "P2"));
        }
        await settle();
        store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
        lastRead(source).answer(series: <CalendarSeries<String>>[d()]);
        await settle();
        store.prefetch(date(2026, 12, 28), date(2027, 1, 3));
        lastRead(source).answer(
          series: <CalendarSeries<String>>[
            d(title: "B", cancelled: <DateTime>[date(2026, 12, 8)]),
          ],
        );
        await settle();
        if (held == "a read") {
          expect(<int>[
            for (final read in openReadsOf(source)) read.first,
          ], <int>[CalendarDates.dayNumber(date(2027, 3, 1))]);
        } else {
          expect(source.heldWrites, hasLength(1));
          expect(source.heldWrites.single.isCompleted, isFalse);
        }
        final shown = store.entriesOn(date(2026, 12, 9));
        expect(store.storedEntry("d@2026-12-08"), p);
        expect(<CalendarEntry<String>>[
          for (final one in shown)
            if (one.id == "d@2026-12-08") one.entry,
        ], <CalendarEntry<String>>[p]);
        if (update != null) {
          source.heldWrites.single.complete(source.replaced.single);
          await settle();
          await update;
          expect(store.storedEntry("d@2026-12-08")?.title, "P2");
          expect(store.storedEntry("d@2026-12-08"), source.replaced.single);
        }
      });
    }
  });

  group("R8 a put the store refuses, or a series write's answer that fails "
      "its validation, leaves the owed value to the first read of its "
      "block", () {
    for (final change in <String>["refused put", "failed answer"]) {
      test("a $change", () async {
        var answer = <CalendarSeries<String>>[standup];
        final one = Watched(() {
          return answer;
        });
        one.store
          ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
          ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
        answer = <CalendarSeries<String>>[
          weekly(
            title: "B",
            rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 20))),
          ),
        ];
        one.store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
        final errors = recordReportedErrors();
        if (change == "refused put") {
          one.changes.add(
            CalendarSeriesPut<String>(
              weekly(title: "P", rule: const BackwardRule()),
            ),
          );
        } else {
          one.source.answerOf = (write) {
            return CalendarZonedSeriesSourceWrite<String>(
              series: <CalendarSeries<String>>[
                weekly(title: "W", rule: const BackwardRule()),
              ],
              removed: write.removed,
              detached: write.detached,
            );
          };
          await expectLater(
            one.store.updateOccurrences(
              CalendarOccurrenceEdit<String>(
                entry: timedEntry(
                  "standup@2026-12-07",
                  ny(2026, 12, 7, 9),
                  ny(2026, 12, 7, 10),
                ).copyWith(title: "W"),
                scope: CalendarEditScope.all,
                rule: mondays,
              ),
              rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
            ),
            throwsA(isA<StateError>()),
          );
        }
        expect(errors, isEmpty);
        final shown = idsOn(one.store, date(2026, 12, 21));
        expect(errors.whereType<StateError>(), hasLength(1));
        expect(errors, hasLength(1));
        expect(
          shown.where((id) {
            return id.startsWith("standup@");
          }),
          isEmpty,
        );
      }, skip: true);
    }
  });

  test("R9 a zone change past a date skipped far from the held days carries "
      "the owed value", () async {
    final apia = tz.getLocation("Pacific/Apia");
    final source = HeldZonedSeriesSource();
    final store = seriesStoreOf(source);
    store.prefetch(date(2011, 6, 1), date(2011, 6, 7));
    lastRead(source).answer();
    await settle();
    store.prefetch(date(2026, 12, 7), date(2026, 12, 12));
    lastRead(source).answer(series: <CalendarSeries<String>>[standup]);
    await settle();
    store.prefetch(date(2026, 12, 14), date(2026, 12, 20));
    lastRead(source).answer(
      series: <CalendarSeries<String>>[weekly(title: "B")],
    );
    await settle();
    for (final instant in <tz.TZDateTime>[
      ny(2011, 6, 1),
      ny(2011, 6, 8),
      ny(2026, 12, 7),
      ny(2026, 12, 21),
    ]) {
      expect(
        apia.timeZone(instant.millisecondsSinceEpoch).offset.inMilliseconds %
            Duration.millisecondsPerMinute,
        0,
        reason: "$instant",
      );
    }
    final builds = debugOccurrenceBuildCount;
    store.zone = apia;
    expect(debugOccurrenceBuildCount - builds, 0);
    expect(titledOn(store, date(2026, 12, 8)), <String>[
      "standup@2026-12-07 B",
    ]);
  }, skip: true);

  test("R11 an owed value's throw over a block that only an earlier value's "
      "edge occurrence reaches is reported at the first read of that "
      "block", () async {
    CalendarSeries<String> night(
      String title, {
      int hour = 22,
      int lengthMinutes = 240,
      CalendarRecurrenceRule? rule,
      Iterable<DateTime> cancelled = const <DateTime>[],
    }) {
      return weekly(
        id: "night",
        first: date(2026, 12, 2),
        hour: hour,
        lengthMinutes: lengthMinutes,
        title: title,
        rule:
            rule ?? ThrowsPastRule(CalendarDates.dayNumber(date(2030, 1, 1))),
        cancelled: cancelled,
      );
    }

    final errors = recordReportedErrors();
    var series = night("A", cancelled: <DateTime>[date(2027, 1, 13)]);
    final source = scripted(() {
      return <CalendarSeries<String>>[series];
    });
    final store = seriesStoreOf(source)
      ..prefetch(date(2027, 1, 14), date(2027, 1, 31));
    await settle();
    source.answersNow = false;
    store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
    source.answersNow = true;
    await settle();
    expect(heldReadsOf(source), hasLength(1));
    series = night("E");
    store.prefetch(date(2026, 11, 2), date(2026, 11, 8));
    await settle();
    series = night(
      "O",
      hour: 9,
      lengthMinutes: 60,
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2027, 1, 20))),
    );
    store.prefetch(date(2026, 11, 16), date(2026, 11, 22));
    await settle();
    store.prefetch(date(2027, 1, 7), date(2027, 1, 13));
    await settle();
    expect(errors, isEmpty);
    store.entriesOn(date(2027, 1, 25));
    expect(errors.whereType<StateError>(), hasLength(1));
  });

  group("R3 CSV3 comparisons against replaced values", () {
    final week1 = d(cancelled: <DateTime>[date(2026, 12, 8)]);
    final making = <CalendarSeries<String>>[
      d(title: "V1"),
      d(title: "V2", cancelled: <DateTime>[date(2026, 12, 8)]),
      d(title: "V3"),
      d(title: "V4", cancelled: <DateTime>[date(2026, 12, 8)]),
    ];

    /// The owing reads of block 650, each answering one of [values].
    Future<void> owe(
      ({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) one,
      List<CalendarSeries<String>> values,
    ) async {
      final weeks = <(DateTime, DateTime)>[
        (date(2026, 12, 14), date(2026, 12, 20)),
        (date(2026, 12, 28), date(2027, 1, 3)),
        (date(2027, 1, 4), date(2027, 1, 10)),
        (date(2027, 1, 11), date(2027, 1, 13)),
      ];
      for (var i = 0; i < values.length; i++) {
        await readOf(
          one,
          weeks[i].$1,
          weeks[i].$2,
          series: <CalendarSeries<String>>[values[i]],
        );
      }
    }

    /// Week 1 read with [week1], then the read of 2026-12-21 to 2026-12-27
    /// sent and held.
    Future<
      ({
        ({HeldZonedSeriesSource source, CachingCalendarStore<String> store})
        one,
        HeldRead held,
      })
    >
    heldRead() async {
      final one = byHand();
      await readOf(
        one,
        date(2026, 12, 7),
        date(2026, 12, 13),
        series: <CalendarSeries<String>>[week1],
      );
      one.store.prefetch(date(2026, 12, 21), date(2026, 12, 27));
      return (one: one, held: lastRead(one.source));
    }

    /// Week 1 and 2026-12-21 to 2026-12-27 read with [week1], the second
    /// with [plain], then an update of [plain] held, and a read of
    /// 2026-12-21 to 2026-12-27 sent after it that leaves [plain] out.
    Future<
      ({
        ({HeldZonedSeriesSource source, CachingCalendarStore<String> store})
        one,
        Future<CalendarEntry<String>> update,
      })
    >
    heldUpdate() async {
      final one = byHand();
      await readOf(
        one,
        date(2026, 12, 7),
        date(2026, 12, 13),
        series: <CalendarSeries<String>>[week1],
      );
      await readOf(
        one,
        date(2026, 12, 21),
        date(2026, 12, 27),
        series: <CalendarSeries<String>>[week1],
        entries: <CalendarEntry<String>>[plain],
      );
      one.source.holdsWrites = true;
      final update = one.store.update(plain.copyWith(title: "P2"));
      unawaited(update.then((_) {}, onError: (Object error) {}));
      await settle();
      expect(one.source.heldWrites, hasLength(1));
      one.store.invalidate(date(2026, 12, 21), date(2026, 12, 27));
      await readOf(
        one,
        date(2026, 12, 21),
        date(2026, 12, 27),
        series: <CalendarSeries<String>>[week1],
      );
      expect(one.store.storedEntry("d@2026-12-08"), isNull);
      return (one: one, update: update);
    }

    /// Expects [store] to hold no entry of `d@2026-12-08`, as the base
    /// commit holds none: no value's occurrence of 2026-12-08, and not
    /// [plain] on 2026-12-22.
    void expectRefused(CachingCalendarStore<String> store) {
      expect(store.storedEntry("d@2026-12-08"), isNull);
      expect(idsOn(store, date(2026, 12, 8)), isEmpty);
      expect(idsOn(store, date(2026, 12, 22)), <String>["d@2026-12-22"]);
    }

    test("(a) four values owed in turn", () async {
      final (:one, :held) = await heldRead();
      await owe(one, making);
      final replays = debugSupersededReplayCount;
      held.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expectRefused(one.store);
      expect(debugSupersededReplayCount, greaterThan(replays));
    });

    test("(b) an update held", () async {
      final (:one, :update) = await heldUpdate();
      await owe(one, making);
      final replays = debugSupersededReplayCount;
      one.source.heldWrites.single.complete(one.source.replaced.single);
      await settle();
      await update;
      expectRefused(one.store);
      expect(debugSupersededReplayCount, greaterThan(replays));
    });

    test("(c) a later value worked out whole", () async {
      final (:one, :held) = await heldRead();
      await owe(one, making.sublist(0, 2));
      one.store.entriesBetween(date(2026, 12, 7), date(2027, 1, 3));
      final replays = debugSupersededReplayCount;
      held.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expectRefused(one.store);
      expect(debugSupersededReplayCount, greaterThan(replays));
    });

    test("(d) four values, each replaced while block 650 is pending for "
        "it", () async {
      final (:one, :held) = await heldRead();
      await readOf(
        one,
        date(2026, 12, 14),
        date(2026, 12, 20),
        series: <CalendarSeries<String>>[making[0]],
      );
      one.store.entriesBetween(date(2026, 12, 7), date(2026, 12, 12));
      await readOf(
        one,
        date(2027, 1, 14),
        date(2027, 1, 20),
        series: <CalendarSeries<String>>[making[1]],
      );
      one.store.entriesBetween(date(2026, 12, 7), date(2026, 12, 12));
      await readOf(
        one,
        date(2027, 2, 15),
        date(2027, 2, 21),
        series: <CalendarSeries<String>>[making[2]],
      );
      await readOf(
        one,
        date(2027, 3, 22),
        date(2027, 3, 28),
        series: <CalendarSeries<String>>[making[3]],
      );
      final replays = debugSupersededReplayCount;
      held.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expectRefused(one.store);
      expect(debugSupersededReplayCount, greaterThan(replays));
    });

    test("(e) a zone change with the update held", () async {
      final (:one, :update) = await heldUpdate();
      await owe(one, making);
      final replays = debugSupersededReplayCount;
      one.store.zone = losAngeles;
      final rise = debugSupersededReplayCount - replays;
      one.source.heldWrites.single.complete(one.source.replaced.single);
      await settle();
      await update;
      expectRefused(one.store);
      expect(rise, greaterThan(0));
    });

    /// (f)'s reads: `d` titled "V" on [ThrowsPastRule] of 2026-12-08 from
    /// 2026-12-01, owed over block 649, then `d` titled "B" cancelling
    /// 2026-12-08, read in block 648, which replaces it.
    Future<void> replaceThrowing(
      ({HeldZonedSeriesSource source, CachingCalendarStore<String> store}) one,
    ) async {
      await readOf(
        one,
        date(2026, 11, 30),
        date(2026, 12, 6),
        series: <CalendarSeries<String>>[
          d(
            title: "V",
            rule: ThrowsPastRule(CalendarDates.dayNumber(date(2026, 12, 8))),
            first: date(2026, 12, 1),
          ),
        ],
      );
      await readOf(
        one,
        date(2026, 11, 1),
        date(2026, 11, 7),
        series: <CalendarSeries<String>>[
          d(title: "B", cancelled: <DateTime>[date(2026, 12, 8)]),
        ],
      );
    }

    test("(f) a throwing block", () async {
      final errors = recordReportedErrors();
      final (:one, :held) = await heldRead();
      await replaceThrowing(one);
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      held.answer(entries: <CalendarEntry<String>>[plain]);
      await settle();
      expect(one.store.storedEntry("d@2026-12-08"), plain);
      expect(idsOn(one.store, date(2026, 12, 8)), isEmpty);
      expect(idsOn(one.store, date(2026, 12, 22)), <String>[
        "d@2026-12-22",
        "d@2026-12-08",
      ]);
      expect(debugSupersededReplayCount, greaterThan(replays));
      expect(errors, hasLength(reported));
      expect(one.store.isStale(date(2026, 12, 10)), isFalse);
    });

    test("(g) the ascending order", () async {
      final errors = recordReportedErrors();
      final one = await storeOfX();
      await readOf(
        one,
        date(2026, 11, 1),
        date(2026, 11, 7),
        series: <CalendarSeries<String>>[xOf("V", date(2026, 12, 13))],
      );
      one.store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      final held = lastRead(one.source);
      await readOf(
        one,
        date(2026, 9, 27),
        date(2026, 10, 3),
        series: <CalendarSeries<String>>[
          xOf(
            "W",
            date(2030, 1, 1),
            cancelled: <DateTime>[date(2026, 12, 12)],
          ),
        ],
      );
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      held.answer(
        entries: <CalendarEntry<String>>[
          timedEntry("x@2026-12-12", ny(2027, 3, 1, 10), ny(2027, 3, 1, 11)),
        ],
      );
      await settle();
      expect(one.store.storedEntry("x@2026-12-12"), isNull);
      expect(idsOn(one.store, date(2026, 12, 12)), isEmpty);
      expect(idsOn(one.store, date(2027, 3, 1)), isEmpty);
      expect(debugSupersededReplayCount, greaterThan(replays));
      expect(errors, hasLength(reported));
    });

    test("(h) a throwing materialization", () async {
      final errors = recordReportedErrors();
      final one = byHand();
      await readOf(
        one,
        date(2026, 12, 7),
        date(2026, 12, 13),
        series: <CalendarSeries<String>>[week1],
      );
      one.source.holdsWrites = true;
      final create = one.store.create(
        timedEntry(null, ny(2027, 3, 1, 10), ny(2027, 3, 1, 11)),
      );
      unawaited(create.then((_) {}, onError: (Object error) {}));
      await settle();
      expect(one.source.heldWrites, hasLength(1));
      await replaceThrowing(one);
      final reported = errors.length;
      zoneOffline(one, losAngeles);
      await settle();
      expect(errors, hasLength(reported));
    });
  });

  group("R7 a carried value replaced while an earlier call is held", () {
    /// A store in New York answered by hand, read on 2026-12-07 to
    /// 2026-12-13 with `d` naming Tokyo and cancelling [early], and on
    /// 2026-12-21 to 2026-12-27 with `d` cancelling [late], in [order],
    /// then changed to Los Angeles with nothing in flight and its re-reads
    /// held.
    Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
    carried({
      required List<DateTime> early,
      required List<DateTime> late,
      bool lateFirst = false,
    }) async {
      final one = byHand();
      final reads = <(DateTime, DateTime, List<DateTime>)>[
        (date(2026, 12, 7), date(2026, 12, 13), early),
        (date(2026, 12, 21), date(2026, 12, 27), late),
      ];
      for (final (first, last, cancelled)
          in lateFirst ? reads.reversed : reads) {
        await readOf(
          one,
          first,
          last,
          series: <CalendarSeries<String>>[
            d(zone: tokyo, cancelled: cancelled),
          ],
        );
      }
      expect(openReadsOf(one.source), isEmpty);
      one.store.zone = losAngeles;
      return one;
    }

    /// `d` naming Tokyo, titled "B", cancelling [date].
    CalendarSeries<String> b(DateTime cancelled) {
      return d(zone: tokyo, title: "B", cancelled: <DateTime>[cancelled]);
    }

    /// A plain entry [id] from 10:00 to 11:00 on 2026-12-09, Los Angeles.
    CalendarEntry<String> plainOn9th(String id) {
      return timedEntry(
        id,
        tz.TZDateTime(losAngeles, 2026, 12, 9, 10),
        tz.TZDateTime(losAngeles, 2026, 12, 9, 11),
      );
    }

    test("(a) two re-reads", () async {
      final one = await carried(
        early: <DateTime>[date(2026, 12, 8)],
        late: const <DateTime>[],
      );
      final open = openReadsOf(one.source);
      expect(<(DateTime, DateTime)>[
        for (final read in open) (dayOf(read.first), dayOf(read.last)),
      ], <(DateTime, DateTime)>[
        (date(2026, 12, 6), date(2026, 12, 13)),
        (date(2026, 12, 20), date(2026, 12, 27)),
      ]);
      open.last.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 8))],
      );
      await settle();
      final replays = debugSupersededReplayCount;
      open.first.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 8))],
        entries: <CalendarEntry<String>>[plainOn9th("d@2026-12-08")],
      );
      await settle();
      expect(one.store.storedEntry("d@2026-12-08"), isNull);
      expect(idsOn(one.store, date(2026, 12, 7)), isEmpty);
      expect(idsOn(one.store, date(2026, 12, 9)), <String>["d@2026-12-10"]);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(b) one read covering every open day", () async {
      final one = await carried(
        early: <DateTime>[date(2026, 12, 8)],
        late: const <DateTime>[],
      );
      final rereads = openReadsOf(one.source);
      one.store.show(date(2026, 12, 6), date(2026, 12, 27));
      final open = openReadsOf(one.source);
      expect(open, hasLength(rereads.length + 1));
      final covering = open.last;
      expect(
        (dayOf(covering.first), dayOf(covering.last)),
        (date(2026, 12, 6), date(2026, 12, 27)),
      );
      expect(rereads, hasLength(2));
      covering.answer(series: <CalendarSeries<String>>[b(date(2026, 12, 8))]);
      await settle();
      final replays = debugSupersededReplayCount;
      rereads.first.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 8))],
        entries: <CalendarEntry<String>>[plainOn9th("d@2026-12-08")],
      );
      await settle();
      expect(one.store.storedEntry("d@2026-12-08"), isNull);
      expect(idsOn(one.store, date(2026, 12, 7)), isEmpty);
      expect(idsOn(one.store, date(2026, 12, 9)), <String>["d@2026-12-10"]);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(c) a forget record", () async {
      final one = await carried(
        early: <DateTime>[date(2026, 12, 22)],
        late: const <DateTime>[],
        lateFirst: true,
      );
      final open = openReadsOf(one.source);
      expect(open, hasLength(2));
      open.last.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 22))],
      );
      await settle();
      final replays = debugSupersededReplayCount;
      open.first.answer(
        series: <CalendarSeries<String>>[b(date(2026, 12, 22))],
        entries: <CalendarEntry<String>>[plainOn9th("d@2026-12-22")],
      );
      await settle();
      expect(
        one.store.storedEntry("d@2026-12-22"),
        plainOn9th("d@2026-12-22"),
      );
      expect(idsOn(one.store, date(2026, 12, 9)), <String>[
        "d@2026-12-22",
        "d@2026-12-10",
      ]);
      expect(idsOn(one.store, date(2026, 12, 21)), isEmpty);
      expect(debugSupersededReplayCount, greaterThan(replays));
    }, skip: true);

    test("(d) the old blocks' order", () async {
      final errors = recordReportedErrors();
      final one = await storeCarryingG(offline: true);
      one.store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      final held = lastRead(one.source);
      await readOf(
        one,
        date(2026, 9, 27),
        date(2026, 10, 3),
        series: <CalendarSeries<String>>[
          xOf(
            "W",
            date(2030, 1, 1),
            cancelled: <DateTime>[date(2026, 12, 12)],
          ),
        ],
      );
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      held.answer(
        entries: <CalendarEntry<String>>[
          timedEntry(
            "x@2026-12-12",
            tz.TZDateTime(losAngeles, 2027, 3, 1, 10),
            tz.TZDateTime(losAngeles, 2027, 3, 1, 11),
          ),
        ],
      );
      await settle();
      expect(one.store.storedEntry("x@2026-12-12"), isNull);
      expect(idsOn(one.store, date(2026, 12, 12)), isEmpty);
      expect(idsOn(one.store, date(2027, 3, 1)), isEmpty);
      expect(debugSupersededReplayCount, greaterThan(replays));
      expect(errors, hasLength(reported));
    }, skip: true);

    /// (e)'s value `a` of `x`, naming New York, weekly from 2026-12-05 at
    /// 23:30 for 90 minutes on [ThrowsPastRule] of 2030-01-01, cancelling
    /// 2026-12-26, titled "A".
    final a = weekly(
      id: "x",
      first: date(2026, 12, 5),
      hour: 23,
      minute: 30,
      lengthMinutes: 90,
      title: "A",
      rule: ThrowsPastRule(CalendarDates.dayNumber(date(2030, 1, 1))),
      cancelled: <DateTime>[date(2026, 12, 26)],
    );

    /// (e)'s store up to its zone change to Los Angeles, which carries "G"
    /// with old block 650 before old block 649.
    Future<({HeldZonedSeriesSource source, CachingCalendarStore<String> store})>
    outOfOrder() async {
      final one = byHand(zone: losAngeles);
      await readOf(
        one,
        date(2026, 12, 13),
        date(2026, 12, 26),
        series: <CalendarSeries<String>>[a],
      );
      zoneOffline(one, newYork);
      expect(one.store.isRead(date(2026, 12, 13)), isFalse);
      expect(one.store.isRead(date(2026, 12, 14)), isTrue);
      await readOf(
        one,
        date(2026, 12, 6),
        date(2026, 12, 12),
        series: <CalendarSeries<String>>[a],
      );
      await readOf(
        one,
        date(2026, 11, 1),
        date(2026, 11, 7),
        series: <CalendarSeries<String>>[
          a.copyWith(
            title: "G",
            rule: ThrowsOnDayRule(CalendarDates.dayNumber(date(2026, 12, 6))),
            cancelled: const <DateTime>[],
          ),
        ],
      );
      zoneOffline(one, losAngeles);
      return one;
    }

    /// `a` titled "W", cancelling 2026-12-12 and 2026-12-26.
    CalendarSeries<String> w() {
      return a.copyWith(
        title: "W",
        cancelled: <DateTime>[date(2026, 12, 12), date(2026, 12, 26)],
      );
    }

    test("(e) old blocks out of ascending order", () async {
      final errors = recordReportedErrors();
      final one = await outOfOrder();
      one.store.prefetch(date(2027, 3, 1), date(2027, 3, 1));
      final held = lastRead(one.source);
      await readOf(
        one,
        date(2026, 9, 27),
        date(2026, 10, 3),
        series: <CalendarSeries<String>>[w()],
      );
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      held.answer(
        entries: <CalendarEntry<String>>[
          timedEntry(
            "x@2026-12-12",
            tz.TZDateTime(losAngeles, 2027, 3, 1, 10),
            tz.TZDateTime(losAngeles, 2027, 3, 1, 11),
          ),
        ],
      );
      await settle();
      expect(one.store.storedEntry("x@2026-12-12"), isNull);
      expect(idsOn(one.store, date(2026, 12, 12)), isEmpty);
      expect(idsOn(one.store, date(2027, 3, 1)), isEmpty);
      expect(debugSupersededReplayCount, greaterThan(replays));
      expect(errors, hasLength(reported));
    }, skip: true);

    test("(f) a carried value materialized", () async {
      final errors = recordReportedErrors();
      final one = await outOfOrder();
      one.source.holdsWrites = true;
      final create = one.store.create(
        timedEntry(
          null,
          tz.TZDateTime(losAngeles, 2027, 3, 1, 10),
          tz.TZDateTime(losAngeles, 2027, 3, 1, 11),
        ),
      );
      await settle();
      expect(one.source.heldWrites, hasLength(1));
      await readOf(
        one,
        date(2026, 9, 27),
        date(2026, 10, 3),
        series: <CalendarSeries<String>>[w()],
      );
      final replays = debugSupersededReplayCount;
      final reported = errors.length;
      zoneOffline(one, newYork);
      final rise = debugSupersededReplayCount - replays;
      final grown = errors.length - reported;
      final sent = one.source.created.single;
      one.source.heldWrites.single.complete(
        timedEntry("x@2026-12-26", sent.start, sent.end),
      );
      await create;
      await settle();
      expect(one.store.storedEntry("x@2026-12-26"), isNull);
      expect(rise, greaterThan(0));
      expect(grown, 0);
    }, skip: true);
  });

  test("R10 a carried value's old blocks decided in the order calls reach "
      "them", () async {
    recordReportedErrors();
    final first = await storeCarryingG();
    final second = await storeCarryingG();
    first.store.entriesOn(date(2026, 12, 13));
    final firstShown = titledOn(first.store, date(2026, 12, 12));
    final secondShown = titledOn(second.store, date(2026, 12, 12));
    expect(
      firstShown.where((shown) {
        return shown.startsWith("x@");
      }),
      isEmpty,
    );
    expect(first.store.storedEntry("x@2026-12-12"), isNull);
    expect(secondShown, contains("x@2026-12-12 G"));
  }, skip: true);

  test("CSV4 the base commit's outcomes with calls in flight", () async {
    final kept = debugSupersededValueCount;
    await _expectDigests("CSV4", _Csv4.new, csv4BaseDigests);
    expect(debugSupersededValueCount, greaterThan(kept));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test("CSV8 the replay over interleavings", () async {
    final replays = debugSupersededReplayCount;
    await _expectDigests("CSV8", _Csv8.new, csv8BaseDigests);
    expect(debugSupersededReplayCount, greaterThan(replays));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test("CSV6 a drop builds no more than the base commit, and marks its "
      "days", () {
    for (final n in <int>[60, 600, 1800]) {
      final owing = TenSeries(freshRules: true, keptFrom: 3);
      final other = TenSeries(freshRules: true, keptFrom: 2);
      final stores = <CachingCalendarStore<String>>[
        owing.held(n),
        other.held(n),
      ];
      final rises = <int>[];
      for (final (index, ten) in <TenSeries>[owing, other].indexed) {
        final store = stores[index];
        ten.left.add("s0");
        final stale = <String>[];
        store.addStaleDaysListener((days) {
          stale.add(
            "${CalendarDates.dayNumber(days.first!)}..${CalendarDates.dayNumber(days.last!)}",
          );
        });
        final before = debugOccurrenceBuildCount;
        store.prefetch(dayOf(block651 + 1), dayOf(block651 + 1));
        rises.add(debugOccurrenceBuildCount - before);
        expect(stale, <String>["${block651 - n}..$block651"], reason: "$n");
        for (var day = block651 - n; day <= block651; day++) {
          expect(store.isStale(dayOf(day)), isTrue, reason: "$n $day");
        }
      }
      expect(rises[0] - rises[1], lessThanOrEqualTo(csv6BaseExtras[n]!));
      List<String> shown(CachingCalendarStore<String> store) {
        return <String>[
          for (var day = block651 - n; day <= block651 + 1; day++)
            for (final one in store.entriesOn(dayOf(day)))
              "${one.id} ${one.entry.title} ${one.entry.payload}",
        ];
      }

      final owingShown = shown(stores[0]);
      expect(owingShown, shown(stores[1]), reason: "$n");
      expect(
        owingShown.where((one) {
          return one.startsWith("s0@");
        }),
        isEmpty,
        reason: "$n",
      );
    }
  });

  group("CSV7 what a removal, a put or an answer stores, with nothing else in "
      "flight", () {
    /// CSL17's setup without its throwing rule: a store over `standup` read
    /// on 2026-12-07 to 2026-12-12 and 2026-12-21 to 2026-12-27, then on
    /// 2026-11-30 to 2026-12-06 with [owed], left owed over the others.
    ({Watched one, void Function(List<CalendarSeries<String>>) answer})
    owing(CalendarSeries<String> owed, {CalendarSeries<String>? first}) {
      var answer = <CalendarSeries<String>>[first ?? standup];
      final one = Watched(() {
        return answer;
      });
      one.store
        ..prefetch(date(2026, 12, 7), date(2026, 12, 12))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      answer = <CalendarSeries<String>>[owed];
      one.store.prefetch(date(2026, 11, 30), date(2026, 12, 6));
      return (
        one: one,
        answer: (series) {
          answer = series;
        },
      );
    }

    /// What [one] shows on each day from 2026-11-23 to 2026-12-27.
    List<String> shownBy(Watched one) {
      return <String>[
        for (
          var day = CalendarDates.dayNumber(date(2026, 11, 23));
          day <= CalendarDates.dayNumber(date(2026, 12, 27));
          day++
        )
          for (final shown in one.store.entriesOn(dayOf(day)))
            "${shown.id} ${shown.entry.title}",
      ];
    }

    /// An edit of `standup@2026-12-07` titled "W", under rules over a
    /// horizon of one day.
    Future<CalendarSeriesWrite<String>> editOf(
      Watched one, {
      String id = "standup@2026-12-07",
      DateTime? day,
    }) {
      final on = day ?? date(2026, 12, 7);
      return one.store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: timedEntry(
            id,
            ny(on.year, on.month, on.day, 9),
            ny(on.year, on.month, on.day, 10),
          ).copyWith(title: "W"),
          scope: CalendarEditScope.all,
          rule: mondays,
        ),
        rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
      );
    }

    test("(a) a contested answer", () async {
      final (:one, :answer) = owing(weekly(title: "B"));
      final stale = <String>[];
      one.store.addStaleDaysListener((days) {
        stale.add(
          "${CalendarDates.dayNumber(days.first!)}.."
          "${CalendarDates.dayNumber(days.last!)}",
        );
      });
      one.source.holdsSeriesWrites = true;
      final write = editOf(one);
      await settle();
      expect(one.source.heldSeriesWrites, hasLength(1));
      answer(<CalendarSeries<String>>[weekly(title: "C")]);
      one.store
        ..invalidate(date(2026, 12, 21), date(2026, 12, 27))
        ..prefetch(date(2026, 12, 21), date(2026, 12, 27));
      final staleBefore = stale.length;
      final readsBefore = one.reads.length;
      one.source.heldSeriesWrites.single.complete(
        one.source.storedWrite(one.source.seriesWrites.single),
      );
      await write;
      await settle();
      expect(one.store.storedSeries("standup")?.title, "C");
      expect(shownBy(one), <String>[
        "standup@2026-12-07 C",
        "standup@2026-12-21 C",
      ]);
      expect(stale.sublist(staleBefore), <String>[
        "${CalendarDates.dayNumber(date(2026, 12, 7))}.."
            "${CalendarDates.dayNumber(date(2026, 12, 21))}",
      ]);
      expect(one.reads.sublist(readsBefore), isEmpty);
    });

    test("(b) a failed answer", () async {
      final (:one, answer: _) = owing(weekly(title: "B"));
      one.source.answerOf = (write) {
        return CalendarZonedSeriesSourceWrite<String>(
          series: <CalendarSeries<String>>[
            ...write.series,
            weekly(id: "other"),
          ],
          removed: write.removed,
          detached: write.detached,
        );
      };
      await expectLater(editOf(one), throwsA(isA<StateError>()));
      expect(shownBy(one), <String>[
        "standup@2026-12-07 B",
        "standup@2026-12-21 B",
      ]);
    });

    test("(c) an answer == to the record", () async {
      final owed = weekly(title: "B");
      final (:one, answer: _) = owing(owed);
      one.source.holdsSeriesWrites = true;
      // A create of a series with no id, which names no occurrence, so its
      // end marks nothing pending and notifies nothing; the source answers
      // it with the record's value.
      final write = one.store.createSeries(
        weekly(id: null, title: "W"),
        rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
      );
      await settle();
      expect(one.source.heldSeriesWrites, hasLength(1));
      final notifications = one.notifications;
      one.source.heldSeriesWrites.single.complete(
        CalendarZonedSeriesSourceWrite<String>(
          series: <CalendarSeries<String>>[owed],
        ),
      );
      await write;
      expect(one.notifications - notifications, 0);
      expect(shownBy(one), <String>[
        "standup@2026-12-07 B",
        "standup@2026-12-21 B",
      ]);
    });

    test("(d) a put whose comparison throws", () async {
      final errors = <Object>[];
      final onError = FlutterError.onError;
      addTearDown(() {
        FlutterError.onError = onError;
      });
      final (:one, :answer) = owing(
        weekly(title: "B", rule: const ThrowingEqualsDaily()),
      );
      FlutterError.onError = (details) {
        errors.add(details.exception);
        if (errors.length == 1) {
          answer(<CalendarSeries<String>>[
            weekly(title: "H", rule: const ThrowingEqualsDaily()),
          ]);
          one.store.prefetch(date(2026, 11, 23), date(2026, 11, 29));
        }
      };
      final reads = one.reads.length;
      one.changes.add(
        CalendarSeriesPut<String>(
          weekly(title: "P", rule: const ThrowingEqualsDaily()),
        ),
      );
      expect(one.reads, hasLength(reads + 1));
      expect(errors, isNotEmpty);
      expect(shownBy(one), <String>[
        for (final day in <int>[7, 8, 9, 10, 11, 12, 21, 22, 23, 24, 25, 26, 27])
          "standup@2026-12-${"$day".padLeft(2, "0")} P",
      ]);
    });

    test("(e) an answer of two series", () async {
      final (:one, answer: _) = owing(weekly(title: "B"));
      final before = debugOccurrenceBuildCount;
      await one.store.updateOccurrences(
        CalendarOccurrenceEdit<String>(
          entry: timedEntry(
            "standup@2026-12-21",
            ny(2026, 12, 21, 9),
            ny(2026, 12, 21, 10),
          ).copyWith(title: "W"),
          scope: CalendarEditScope.thisAndFollowing,
        ),
        rulesOf(const UnrestrictedEditPolicy<String>(), horizonDays: 1),
      );
      expect(one.source.seriesWrites.single.series, hasLength(2));
      expect(debugOccurrenceBuildCount - before, 15);
      expect(shownBy(one), <String>[
        "standup@2026-12-07 B",
        "s1@2026-12-21 W",
      ]);
    });
  });

  group("CSV5 a carried value", () {
    setUp(() {
      _Csv5Store.stray = <Object>[];
      final onError = FlutterError.onError;
      FlutterError.onError = (details) {
        (_Csv5Store.reporting ?? _Csv5Store.stray).add(details.exception);
      };
      addTearDown(() {
        FlutterError.onError = onError;
        expect(_Csv5Store.stray, isEmpty);
      });
    });

    /// What [store] shows on each day from [first] to [last] of its clock:
    /// each entry's day number, id, title and payload.
    List<String> shownOver(
      CachingCalendarStore<String> store,
      DateTime first,
      DateTime last,
    ) {
      return <String>[
        for (
          var day = CalendarDates.dayNumber(first);
          day <= CalendarDates.dayNumber(last);
          day++
        )
          for (final shown in store.entriesOn(dayOf(day)))
            "$day ${shown.id} ${shown.entry.title} ${shown.entry.payload}",
      ];
    }

    /// Requires [carrying] and [reference] to show the same entries on each
    /// day from [first] to [last], read within their runs, and then to have
    /// reported the same errors.
    Future<void> compare(
      _Csv5Store carrying,
      _Csv5Store reference,
      DateTime first,
      DateTime last,
      String at,
    ) async {
      final shown = <List<String>>[];
      for (final one in <_Csv5Store>[carrying, reference]) {
        late List<String> over;
        await one.run(() {
          over = shownOver(one.store, first, last);
        });
        shown.add(over);
      }
      expect(shown[0], shown[1], reason: at);
      expect(
        <String>[for (final error in carrying.errors) "$error"],
        <String>[for (final error in reference.errors) "$error"],
        reason: at,
      );
    }

    /// A series [id] naming Asia/Tokyo, weekly from [first], 2026-11-15 by
    /// default, at [hour]:[minute] for [minutes], titled [title], on
    /// [ThrowsPastRule] of [lastDay].
    CalendarSeries<String> tokyoWeekly(
      String id,
      String title,
      DateTime lastDay, {
      required int hour,
      required int minute,
      required int minutes,
      DateTime? first,
    }) {
      return weekly(
        id: id,
        first: first ?? date(2026, 11, 15),
        hour: hour,
        minute: minute,
        lengthMinutes: minutes,
        zone: tokyo,
        title: title,
        rule: ThrowsPastRule(CalendarDates.dayNumber(lastDay)),
      );
    }

    /// `t`, weekly from 2026-11-17 at 23:30 Tokyo for 90 minutes, so 09:30
    /// to 11:00 in New York and 06:30 to 08:00 in Los Angeles of its dates.
    CalendarSeries<String> tOf(String title, DateTime lastDay) {
      return tokyoWeekly(
        "t",
        title,
        lastDay,
        hour: 23,
        minute: 30,
        minutes: 90,
        first: date(2026, 11, 17),
      );
    }

    /// The value the carrying store's last read owes, on [ThrowsPastRule] of
    /// 2026-12-10, which throws over 2026-12-14 to 2026-12-20, New York,
    /// and over no other held day.
    final owedT = tOf("G", date(2026, 12, 10));

    /// The setup of the comparisons and the crossings: two stores holding
    /// 2026-11-30 to 2026-12-06 and 2026-12-14 to 2026-12-20, New York, the
    /// first read sent first and answered last with [owedT], the second
    /// answering no series, so [owedT] is owed over block 650 holding a
    /// failed run there; then the reference reads every held day with
    /// `entriesBetween`, its builds across that read in `rise`.
    Future<({_Csv5Store carrying, _Csv5Store reference, int rise})>
    pairOf() async {
      final carrying = _Csv5Store();
      final reference = _Csv5Store();
      for (final one in <_Csv5Store>[carrying, reference]) {
        await one.run(() {
          one.store
            ..prefetch(date(2026, 11, 30), date(2026, 12, 6))
            ..prefetch(date(2026, 12, 14), date(2026, 12, 20));
        });
        expect(one.reads, hasLength(2));
        await one.run(() {
          one.reads[1].answer();
        });
        await one.run(() {
          one.reads[0].answer(series: <CalendarSeries<String>>[owedT]);
        });
        // The owing read reports the throw over the failed run.
        expect(one.errors, hasLength(1));
      }
      final before = debugOccurrenceBuildCount;
      await reference.run(() {
        reference.store.entriesBetween(date(2026, 11, 30), date(2026, 12, 20));
      });
      return (
        carrying: carrying,
        reference: reference,
        rise: debugOccurrenceBuildCount - before,
      );
    }

    /// Changes [one]'s zone to Los Angeles with its re-reads held, and
    /// shows they are the two runs', the earlier run's first.
    Future<void> toLosAngeles(_Csv5Store one) async {
      final sent = one.reads.length;
      await one.run(() {
        one.store.zone = losAngeles;
      });
      expect(
        <DateTime>[
          for (final read in one.reads.sublist(sent)) daysOf(read.read).first,
        ],
        <DateTime>[date(2026, 11, 29), date(2026, 12, 13)],
      );
    }

    test("the comparisons", () async {
      final (:carrying, :reference, rise: _) = await pairOf();
      await toLosAngeles(carrying);
      await toLosAngeles(reference);
      final first = date(2026, 11, 20);
      final last = date(2026, 12, 22);
      await compare(
        carrying,
        reference,
        first,
        last,
        "with the re-reads unanswered",
      );
      final answered = tOf("H", date(2030, 1, 1));
      for (final one in <_Csv5Store>[carrying, reference]) {
        await one.run(() {
          one.reads[3].answer(series: <CalendarSeries<String>>[answered]);
        });
      }
      await compare(
        carrying,
        reference,
        first,
        last,
        "after the later-sent re-read answers",
      );
      for (final one in <_Csv5Store>[carrying, reference]) {
        await one.run(() {
          one.reads[2].answer(series: <CalendarSeries<String>>[owedT]);
        });
      }
      await compare(carrying, reference, first, last, "after both answer");
    });

    test("a drop", () async {
      final (:carrying, :reference, :rise) = await pairOf();
      // A day the read opens, on which `t`'s record makes `t@2026-11-24`.
      final day = CalendarDates.dayNumber(date(2026, 11, 24));
      final stale = <List<String>>[];
      final rises = <int>[];
      for (final one in <_Csv5Store>[carrying, reference]) {
        final before = debugOccurrenceBuildCount;
        await toLosAngeles(one);
        final reported = <String>[];
        one.store.addStaleDaysListener((days) {
          reported.add(
            "${CalendarDates.dayNumber(days.first!)}.."
            "${CalendarDates.dayNumber(days.last!)}",
          );
        });
        final sent = one.reads.length;
        await one.run(() {
          one.store.prefetch(dayOf(day), dayOf(day));
        });
        expect(one.reads, hasLength(sent + 1));
        await one.run(() {
          one.reads.last.answer();
        });
        expect(one.store.storedSeries("t"), isNull);
        rises.add(debugOccurrenceBuildCount - before);
        stale.add(<String>[
          ...reported,
          for (
            var at = CalendarDates.dayNumber(date(2026, 11, 20));
            at <= CalendarDates.dayNumber(date(2026, 12, 22));
            at++
          )
            "$at ${one.store.isStale(dayOf(at))}",
        ]);
      }
      expect(stale[0], stale[1]);
      expect(stale[0].first, contains(".."));
      // The builds of the carried value's expansion over the read's one
      // opened run, which holds its first and its last day.
      final before = debugOccurrenceBuildCount;
      occurrencesOverDays(owedT, day, day, losAngeles);
      final edges = debugOccurrenceBuildCount - before;
      expect(rises[0], lessThanOrEqualTo(rises[1] + rise + edges));
      await compare(
        carrying,
        reference,
        date(2026, 11, 20),
        date(2026, 12, 22),
        "after the drop",
      );
    });

    test("a removal", () async {
      final (:carrying, :reference, :rise) = await pairOf();
      final rises = <int>[];
      for (final one in <_Csv5Store>[carrying, reference]) {
        final before = debugOccurrenceBuildCount;
        await toLosAngeles(one);
        if (identical(one, carrying)) {
          await one.run(() {
            one.changes.add(const CalendarSeriesRemoved<String>("t"));
          });
        }
        rises.add(debugOccurrenceBuildCount - before);
      }
      await reference.run(() {
        reference.changes.add(const CalendarSeriesRemoved<String>("t"));
      });
      expect(rises[0], lessThanOrEqualTo(rises[1] + rise));
      await compare(
        carrying,
        reference,
        date(2026, 11, 20),
        date(2026, 12, 22),
        "after the removal",
      );
    });

    test("a second zone change", () async {
      final (:carrying, :reference, :rise) = await pairOf();
      final rises = <int>[];
      for (final one in <_Csv5Store>[carrying, reference]) {
        final before = debugOccurrenceBuildCount;
        await toLosAngeles(one);
        await one.run(() {
          one.reads[2].fail(StateError("offline"));
          one.reads[3].fail(StateError("offline"));
        });
        one.source
          ..answersNow = true
          ..seriesOf = (read) {
            return <CalendarSeries<String>>[owedT];
          };
        await one.run(() {
          one.store.zone = newYork;
        });
        rises.add(debugOccurrenceBuildCount - before);
      }
      expect(rises[0], lessThanOrEqualTo(rises[1] + rise));
      await compare(
        carrying,
        reference,
        date(2026, 11, 20),
        date(2026, 12, 22),
        "after the second zone change",
      );
      expect(carrying.errors, hasLength(1));
      expect(reference.errors, hasLength(1));
    });

    /// Two stores reading [reads] in order, New York, each answering
    /// [first], then a read of 2026-11-15 to 2026-11-21 answering [owed];
    /// the reference then reads every held day with `entriesBetween`, and
    /// both change to Los Angeles with their re-reads held.
    Future<({_Csv5Store carrying, _Csv5Store reference})> carriedOver(
      List<(DateTime, DateTime)> reads,
      CalendarSeries<String> first,
      CalendarSeries<String> owed,
    ) async {
      final carrying = _Csv5Store();
      final reference = _Csv5Store();
      for (final one in <_Csv5Store>[carrying, reference]) {
        for (final (from, to) in <(DateTime, DateTime)>[
          ...reads,
          (date(2026, 11, 15), date(2026, 11, 21)),
        ]) {
          final sent = one.reads.length;
          await one.run(() {
            one.store.prefetch(from, to);
          });
          expect(one.reads, hasLength(sent + 1));
          await one.run(() {
            one.reads.last.answer(
              series: <CalendarSeries<String>>[
                if (from == date(2026, 11, 15)) owed else first,
              ],
            );
          });
        }
        expect(one.errors, isEmpty);
      }
      await reference.run(() {
        reference.store.entriesBetween(date(2026, 11, 29), date(2026, 12, 19));
      });
      for (final one in <_Csv5Store>[carrying, reference]) {
        await one.run(() {
          one.store.zone = losAngeles;
        });
      }
      return (carrying: carrying, reference: reference);
    }

    for (final order in <List<int>>[
      <int>[10, 16],
      <int>[16, 10],
    ]) {
      test("a partition, reading 2026-12-${order.first} first", () async {
        final (:carrying, :reference) = await carriedOver(
          <(DateTime, DateTime)>[(date(2026, 11, 29), date(2026, 12, 19))],
          tokyoWeekly(
            "u",
            "A",
            date(2030, 1, 1),
            hour: 16,
            minute: 30,
            minutes: 90,
          ),
          tokyoWeekly(
            "u",
            "G",
            date(2026, 12, 16),
            hour: 16,
            minute: 30,
            minutes: 90,
          ),
        );
        for (final day in order) {
          final shown = <List<String>>[];
          for (final one in <_Csv5Store>[carrying, reference]) {
            late List<String> on;
            await one.run(() {
              on = titledOn(one.store, date(2026, 12, day));
            });
            shown.add(on);
          }
          expect(shown[0], shown[1], reason: "2026-12-$day");
        }
        await compare(
          carrying,
          reference,
          date(2026, 11, 28),
          date(2026, 12, 20),
          "after both calls",
        );
        for (final one in <_Csv5Store>[carrying, reference]) {
          late List<String> over;
          await one.run(() {
            over = shownOver(one.store, date(2026, 11, 28), date(2026, 12, 20));
          });
          expect(
            over.where((shown) {
              return shown.contains("u@2026-12-13");
            }),
            isEmpty,
          );
        }
      });
    }

    test("a chain", () async {
      final (:carrying, :reference) = await carriedOver(
        <(DateTime, DateTime)>[
          (date(2026, 12, 13), date(2026, 12, 19)),
          (date(2026, 11, 29), date(2026, 12, 12)),
        ],
        tokyoWeekly(
          "w",
          "A",
          date(2030, 1, 1),
          hour: 13,
          minute: 30,
          minutes: 270,
        ),
        tokyoWeekly(
          "w",
          "G",
          date(2026, 12, 16),
          hour: 13,
          minute: 30,
          minutes: 270,
        ),
      );
      for (final day in <int>[13, 12]) {
        for (final one in <_Csv5Store>[carrying, reference]) {
          late List<String> on;
          await one.run(() {
            on = titledOn(one.store, date(2026, 12, day));
          });
          expect(on, contains("w@2026-12-13 G"), reason: "2026-12-$day");
        }
      }
      await compare(
        carrying,
        reference,
        date(2026, 11, 28),
        date(2026, 12, 20),
        "after both calls",
      );
    });

    group("the clock", () {
      /// Africa/Monrovia, whose offset is not a whole number of minutes on
      /// 1971-06-01 and is one through 1973.
      tz.Location monrovia() {
        final zone = tz.getLocation("Africa/Monrovia");
        expect(
          zone
                  .timeZone(ny(1971, 6, 1, 9).millisecondsSinceEpoch)
                  .offset
                  .inMilliseconds %
              Duration.millisecondsPerMinute,
          isNot(0),
        );
        for (
          var day = CalendarDates.dayNumber(date(1972, 12, 20));
          day <= CalendarDates.dayNumber(date(1973, 2, 25));
          day++
        ) {
          final at = CalendarDates.dateOfDayNumber(day, zone: newYork);
          expect(
            zone.timeZone(at.millisecondsSinceEpoch).offset.inMilliseconds %
                Duration.millisecondsPerMinute,
            0,
          );
        }
        return zone;
      }

      /// The series `m`, daily from [first] for one date, with [cancelled],
      /// [changes] and [lengthMinutes].
      CalendarSeries<String> mOf({
        DateTime? first,
        Iterable<DateTime> cancelled = const <DateTime>[],
        Map<DateTime, CalendarOccurrenceChange<String>> changes =
            const <DateTime, Never>{},
        int lengthMinutes = 60,
      }) {
        return weekly(
          id: "m",
          first: first ?? date(1971, 6, 1),
          rule: CalendarDailyRecurrence(),
          ending: CalendarRecurrenceEnd.afterCount(1),
          cancelled: cancelled,
          changes: changes,
          lengthMinutes: lengthMinutes,
        );
      }

      /// Reads [first] to [last] again after an `invalidate`, answered with
      /// [series].
      Future<void> readAgain(
        ({HeldZonedSeriesSource source, CachingCalendarStore<String> store})
        one,
        DateTime first,
        DateTime last,
        CalendarSeries<String> series,
      ) async {
        one.store.invalidate(first, last);
        await readOf(one, first, last, series: <CalendarSeries<String>>[series]);
      }

      test("a made occurrence the clock cannot hold", () async {
        final zone = monrovia();
        final one = byHand();
        final m = mOf();
        await readOf(
          one,
          date(1971, 6, 1),
          date(1971, 6, 7),
          series: <CalendarSeries<String>>[m],
        );
        await readAgain(
          one,
          date(1971, 6, 1),
          date(1971, 6, 7),
          mOf(cancelled: <DateTime>[date(1971, 6, 1)]),
        );
        expect(one.store.storedSeries("m")!.cancelled, <DateTime>{
          date(1971, 6, 1),
        });
        expect(idsOn(one.store, date(1971, 6, 1)), isEmpty);
        await readOf(
          one,
          date(1971, 5, 17),
          date(1971, 5, 23),
          series: <CalendarSeries<String>>[m],
        );
        expect(() {
          one.store.zone = zone;
        }, throwsArgumentError);
        expect(one.store.zone, newYork);
        expect(idsOn(one.store, date(1971, 6, 1)), <String>["m@1971-06-01"]);
      });

      test("a held occurrence the clock cannot hold", () async {
        final zone = monrovia();
        final one = byHand();
        await readOf(
          one,
          date(1973, 1, 8),
          date(1973, 1, 14),
          series: <CalendarSeries<String>>[mOf(lengthMinutes: 590 * 1440)],
        );
        expect(
          one.store.storedEntry("m@1971-06-01")?.end,
          ny(1971, 6, 1, 9).add(const Duration(minutes: 590 * 1440)),
        );
        await readOf(
          one,
          date(1973, 2, 12),
          date(1973, 2, 18),
          series: <CalendarSeries<String>>[
            mOf(cancelled: <DateTime>[date(1971, 6, 1)]),
          ],
        );
        one.store.zone = zone;
        expect(one.store.zone, zone);
        expect(one.store.storedEntry("m@1971-06-01"), isNull);
      });

      test("an own change the clock cannot hold", () async {
        final zone = monrovia();
        final one = byHand();
        final changed = mOf(
          first: date(1973, 1, 10),
          changes: <DateTime, CalendarOccurrenceChange<String>>{
            date(1973, 1, 10): CalendarOccurrenceChange<String>(
              times: (
                start: ny(1971, 6, 1, 9),
                end: ny(1973, 1, 10, 10),
                isAllDay: false,
              ),
            ),
          },
        );
        await readOf(
          one,
          date(1973, 1, 8),
          date(1973, 1, 14),
          series: <CalendarSeries<String>>[changed],
        );
        expect(
          one.store.storedEntry("m@1973-01-10")?.start,
          ny(1971, 6, 1, 9),
        );
        await readAgain(
          one,
          date(1973, 1, 8),
          date(1973, 1, 14),
          mOf(
            first: date(1973, 1, 10),
            cancelled: <DateTime>[date(1973, 1, 10)],
          ),
        );
        expect(one.store.storedEntry("m@1973-01-10"), isNull);
        await readOf(
          one,
          date(1973, 2, 12),
          date(1973, 2, 18),
          series: <CalendarSeries<String>>[changed],
        );
        expect(() {
          one.store.zone = zone;
        }, throwsArgumentError);
        expect(one.store.zone, newYork);
        expect(
          one.store.storedEntry("m@1973-01-10")?.start,
          ny(1971, 6, 1, 9),
        );
      });

      test("a date skipped whole near the held days", () async {
        final apia = tz.getLocation("Pacific/Apia");
        final skipped = CalendarDates.dayNumber(date(2011, 12, 30));
        final read = CalendarDates.dateOfDayNumber(skipped, zone: apia);
        expect(
          date(read.year, read.month, read.day).isAfter(date(2011, 12, 30)),
          isTrue,
        );
        CalendarSeries<String> aOf({
          Iterable<DateTime> cancelled = const <DateTime>[],
        }) {
          return CalendarSeries<String>(
            id: "a",
            start: tz.TZDateTime(newYork, 2011, 12, 30),
            end: tz.TZDateTime(newYork, 2011, 12, 31),
            isAllDay: true,
            rule: CalendarDailyRecurrence(),
            ending: CalendarRecurrenceEnd.afterCount(1),
            zone: newYork,
            title: "a",
            color: seriesBlue,
            payload: "a",
            cancelled: cancelled,
          );
        }

        final one = byHand();
        final a = aOf();
        await readOf(
          one,
          date(2011, 12, 26),
          date(2012, 1, 1),
          series: <CalendarSeries<String>>[a],
        );
        expect(idsOn(one.store, date(2011, 12, 30)), <String>["a@2011-12-30"]);
        await readAgain(
          one,
          date(2011, 12, 26),
          date(2012, 1, 1),
          aOf(cancelled: <DateTime>[date(2011, 12, 30)]),
        );
        expect(idsOn(one.store, date(2011, 12, 30)), isEmpty);
        await readOf(
          one,
          date(2011, 12, 5),
          date(2011, 12, 11),
          series: <CalendarSeries<String>>[a],
        );
        expect(() {
          one.store.zone = apia;
        }, throwsArgumentError);
        expect(one.store.zone, newYork);
        expect(idsOn(one.store, date(2011, 12, 30)), <String>["a@2011-12-30"]);
      });
    });
  });
}
