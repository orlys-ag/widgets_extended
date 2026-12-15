/// The series sources the caching store's series tests read and write
/// through: [HeldZonedSeriesSource], whose entry and series reads the tests
/// answer by hand or which answers them within the call, and
/// [HeldAvailabilitySeriesSource], which answers availability too, their
/// series calls in [HeldSeriesCalls]; the rules a series must not be
/// expanded with, [BackwardRule] and [ThrowsPastRule]; and what the
/// series test files share: their zones, `standup` and its kin, the rules
/// they check writes under, the store they read through and
/// [recordReportedErrors], which records what the store reports; and the
/// sources the lazy series tests build on: [OpaqueDaily], a rule of no
/// value equality, [block651] and [dayOf], [TenSeries], [scripted] and the
/// [Watched] store over it.
library;

import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';
import 'zoned_source_doubles.dart';

/// The series calls of a held zoned source: each `readSeries` recorded in
/// [seriesReads] for the test to answer, or while [answersNow] answered
/// within the call from [seriesOf] and recorded in [seriesReadsNow]; an
/// error [readErrorOf] answers for a read thrown within the call by both
/// `read` and `readSeries`; each `writeSeries` recorded in [seriesWrites]
/// and answered within the call through [answerOf], or held in
/// [heldSeriesWrites] while [holdsSeriesWrites], or failed with
/// [writeError] within the call where it is set; and while
/// [holdsWritesSync], each `replace` recorded in `replaced` and held in
/// [syncHeldWrites], a `Completer.sync`, so a test's `complete` runs the
/// store's answer within that call.
mixin HeldSeriesCalls on HeldZonedSource
    implements CalendarZonedSeriesSource<String> {
  /// The `readSeries` calls held for the test to answer, in order.
  final List<ZonedCall<List<CalendarSeries<String>>>> seriesReads =
      <ZonedCall<List<CalendarSeries<String>>>>[];

  /// The series a `readSeries` answered within the call answers.
  List<CalendarSeries<String>> Function(CalendarZonedRead read) seriesOf =
      (read) {
        return <CalendarSeries<String>>[];
      };

  /// Each series read answered within the call.
  final List<CalendarZonedRead> seriesReadsNow = <CalendarZonedRead>[];

  /// The error `read` and `readSeries` throw within the call for a read,
  /// or null for none.
  Object? Function(CalendarZonedRead read) readErrorOf = (read) {
    return null;
  };

  /// Each write `writeSeries` received, in order.
  final List<CalendarZonedSeriesSourceWrite<String>> seriesWrites =
      <CalendarZonedSeriesSourceWrite<String>>[];

  /// Whether `writeSeries` holds its call for the test to answer.
  bool holdsSeriesWrites = false;

  /// The `writeSeries` calls held while [holdsSeriesWrites], in order.
  final List<Completer<CalendarZonedSeriesSourceWrite<String>>>
  heldSeriesWrites = <Completer<CalendarZonedSeriesSourceWrite<String>>>[];

  /// What `writeSeries` fails with within the call while set.
  Object? writeError;

  /// Whether `replace` holds its call in [syncHeldWrites].
  bool holdsWritesSync = false;

  /// The `replace` calls held while [holdsWritesSync], in order.
  final List<Completer<CalendarEntry<String>>> syncHeldWrites =
      <Completer<CalendarEntry<String>>>[];

  int _seriesIds = 0;
  int _detachedIds = 0;

  /// What a `writeSeries` answered within the call answers for its write:
  /// by default the write with each series of no id named `s<n>` and each
  /// detached entry of no id `d<n>`, each n counting from 1.
  late CalendarZonedSeriesSourceWrite<String> Function(
    CalendarZonedSeriesSourceWrite<String> write,
  )
  answerOf = storedWrite;

  /// [write] as the source stores it: each series of no id named `s<n>`
  /// and each detached entry of no id `d<n>`.
  CalendarZonedSeriesSourceWrite<String> storedWrite(
    CalendarZonedSeriesSourceWrite<String> write,
  ) {
    return CalendarZonedSeriesSourceWrite<String>(
      series: <CalendarSeries<String>>[
        for (final series in write.series)
          series.id == null ? series.copyWith(id: "s${++_seriesIds}") : series,
      ],
      removed: write.removed,
      detached: <CalendarEntry<String>>[
        for (final entry in write.detached)
          entry.id == null ? entry.copyWith(id: "d${++_detachedIds}") : entry,
      ],
    );
  }

  @override
  int get calls {
    return super.calls +
        seriesReads.length +
        seriesReadsNow.length +
        seriesWrites.length;
  }

  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) {
    final error = readErrorOf(read);
    if (error != null) {
      throw error;
    }
    return super.read(read);
  }

  @override
  Future<List<CalendarSeries<String>>> readSeries(CalendarZonedRead read) {
    final error = readErrorOf(read);
    if (error != null) {
      throw error;
    }
    if (answersNow) {
      seriesReadsNow.add(read);
      return SynchronousFuture<List<CalendarSeries<String>>>(seriesOf(read));
    }
    final call = ZonedCall<List<CalendarSeries<String>>>(read);
    seriesReads.add(call);
    return call.completer.future;
  }

  @override
  Future<CalendarZonedSeriesSourceWrite<String>> writeSeries(
    CalendarZonedSeriesSourceWrite<String> write,
  ) {
    seriesWrites.add(write);
    final error = writeError;
    if (error != null) {
      return Future<CalendarZonedSeriesSourceWrite<String>>.error(error);
    }
    if (holdsSeriesWrites) {
      final call = Completer<CalendarZonedSeriesSourceWrite<String>>();
      heldSeriesWrites.add(call);
      return call.future;
    }
    return SynchronousFuture<CalendarZonedSeriesSourceWrite<String>>(
      answerOf(write),
    );
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    if (holdsWritesSync) {
      replaced.add(entry);
      final call = Completer<CalendarEntry<String>>.sync();
      syncHeldWrites.add(call);
      return call.future;
    }
    return super.replace(entry);
  }
}

/// A [HeldZonedSource] that stores series, booking each occurrence as it
/// comes within [rollingHorizonDays] where given.
class HeldZonedSeriesSource extends HeldZonedSource with HeldSeriesCalls {
  HeldZonedSeriesSource({this.rollingHorizonDays});

  @override
  final int? rollingHorizonDays;
}

/// A [HeldZonedAvailabilitySource] that stores series: it answers
/// availability, entries and series alike.
class HeldAvailabilitySeriesSource extends HeldZonedAvailabilitySource
    with HeldSeriesCalls {
  HeldAvailabilitySeriesSource({this.rollingHorizonDays});

  @override
  final int? rollingHorizonDays;
}

/// A rule that answers the first date when asked from it or before, as a
/// series requires of its rule, and the day before the one asked from any
/// later day, so an expansion past the first date throws a [StateError].
final class BackwardRule extends CalendarRecurrenceRule {
  const BackwardRule();

  @override
  int? firstDayFrom(int first, int day) {
    return day <= first ? first : day - 1;
  }
}

/// A rule making every seventh day from the first that throws a
/// [StateError] from `firstDayFrom` asked from a day after [lastDay], a
/// day number.
final class ThrowsPastRule extends CalendarRecurrenceRule {
  const ThrowsPastRule(this.lastDay);

  final int lastDay;

  @override
  int? firstDayFrom(int first, int day) {
    if (day > lastDay) {
      throw StateError("ThrowsPastRule asked from past its last day");
    }
    final asked = day < first ? first : day;
    final offset = (asked - first) % 7;
    return offset == 0 ? asked : asked + 7 - offset;
  }
}

/// The colour of every entry and series the tests build.
const Color seriesBlue = Color(0xFF3366CC);

/// America/New_York, the zone "such a store" reads.
tz.Location get newYork {
  return tz.getLocation("America/New_York");
}

/// America/Los_Angeles, the zone the tests move a store to.
tz.Location get losAngeles {
  return tz.getLocation("America/Los_Angeles");
}

/// New York's [hour]:[minute] of [year]-[month]-[day].
tz.TZDateTime ny(int year, int month, int day, [int hour = 0, int minute = 0]) {
  return tz.TZDateTime(newYork, year, month, day, hour, minute);
}

/// The plain date [year]-[month]-[day].
DateTime date(int year, int month, int day) {
  return DateTime(year, month, day);
}

/// Every Monday.
CalendarWeeklyRecurrence get mondays {
  return CalendarWeeklyRecurrence(weekdays: CalendarWeekdaySet.of(<int>[0]));
}

/// A weekly series [id] on Mondays, by default `standup`: from [first],
/// 2026-12-07 by default, at [hour]:[minute] New York for an hour, naming
/// New York, booked on [resources], [stylistA] by default.
CalendarSeries<String> weekly({
  String? id = "standup",
  int hour = 9,
  int minute = 0,
  DateTime? first,
  String? title,
  CalendarRecurrenceRule? rule,
  CalendarRecurrenceEnd ending = const CalendarRecurrenceEnd.never(),
  tz.Location? zone,
  Set<CalendarResource>? resources,
  Iterable<DateTime> cancelled = const <DateTime>[],
  Map<DateTime, CalendarOccurrenceChange<String>> changes =
      const <DateTime, Never>{},
  int lengthMinutes = 60,
}) {
  final day = first ?? date(2026, 12, 7);
  final on = zone ?? newYork;
  final start = tz.TZDateTime(on, day.year, day.month, day.day, hour, minute);
  return CalendarSeries<String>(
    id: id,
    start: start,
    end: start.add(Duration(minutes: lengthMinutes)),
    rule: rule ?? mondays,
    ending: ending,
    zone: on,
    title: title ?? id ?? "draft",
    color: seriesBlue,
    payload: id ?? "draft",
    resources: resources ?? <CalendarResource>{stylistA},
    cancelled: cancelled,
    changes: changes,
  );
}

/// `standup`, a weekly series on Mondays 09:00 to 10:00 New York from
/// 2026-12-07, booked on [stylistA].
CalendarSeries<String> get standup {
  return weekly();
}

/// A timed entry [id] from [start] to [end], booked on [resources].
CalendarEntry<String> timedEntry(
  String? id,
  DateTime start,
  DateTime end, {
  Set<CalendarResource>? resources,
}) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: id ?? "draft",
    color: seriesBlue,
    payload: id ?? "draft",
    resources: resources ?? <CalendarResource>{stylistA},
  );
}

/// The rules of [policy] in all-day hours on a slot of 15 minutes, at
/// 2026-12-06 12:00 New York, today 2026-12-06.
CalendarSeriesRules<String> rulesOf(
  CalendarEditPolicy<String> policy, {
  int horizonDays = CalendarSeriesRules.defaultHorizonDays,
}) {
  return CalendarSeriesRules<String>(
    editRules: CalendarEditRules<String>(
      policy: policy,
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    ),
    now: CalendarNow(time: ny(2026, 12, 6, 12), today: date(2026, 12, 6)),
    horizonDays: horizonDays,
  );
}

/// The rules of [UnrestrictedEditPolicy].
CalendarSeriesRules<String> get unrestricted {
  return rulesOf(const UnrestrictedEditPolicy<String>());
}

/// The rules of [NoResourceOverlapsPolicy] over [Stylist]s, with
/// [horizonDays].
CalendarSeriesRules<String> noOverlaps({
  int horizonDays = CalendarSeriesRules.defaultHorizonDays,
}) {
  return rulesOf(
    const NoResourceOverlapsPolicy<String, Stylist>(),
    horizonDays: horizonDays,
  );
}

/// "Such a store": a `CachingCalendarStore<String>.zoned` over [source] on
/// New York, with no read-ahead, disposed after the test.
CachingCalendarStore<String> seriesStoreOf(
  HeldZonedSource source, {
  Stream<CalendarSourceChange<String>>? changes,
  tz.Location? zone,
}) {
  final store = CachingCalendarStore<String>.zoned(
    dataSource: source,
    zone: zone ?? newYork,
    changes: changes,
  );
  addTearDown(() {
    if (!_disposed.contains(store)) {
      store.dispose();
    }
  });
  return store;
}

final Set<CachingCalendarStore<String>> _disposed =
    <CachingCalendarStore<String>>{};

/// Disposes [store], once, so the tear-down leaves it.
void disposeStore(CachingCalendarStore<String> store) {
  if (_disposed.add(store)) {
    store.dispose();
  }
}

/// Shows week 1, 2026-12-07 to 2026-12-13.
void showWeek1(CachingCalendarStore<String> store) {
  store.show(date(2026, 12, 7), date(2026, 12, 13));
}

/// Records each error [FlutterError.reportError] reports until the test
/// ends.
List<Object> recordReportedErrors() {
  final errors = <Object>[];
  final onError = FlutterError.onError;
  FlutterError.onError = (details) {
    errors.add(details.exception);
  };
  addTearDown(() {
    FlutterError.onError = onError;
  });
  return errors;
}

/// Lets the futures the held calls' answers resolve run.
Future<void> settle() {
  return pumpEventQueue();
}

/// The read calls of [source], entries and series, in pairs by their
/// [CalendarZonedRead]: each read the store sent and the test answers.
final class HeldRead {
  HeldRead(this.entries, this.series);

  final ZonedCall<List<CalendarEntry<String>>> entries;
  final ZonedCall<List<CalendarSeries<String>>>? series;

  CalendarZonedRead get read {
    return entries.read;
  }

  /// The day number of the read's first day.
  int get first {
    return CalendarDates.dayNumber(read.first);
  }

  /// The day number of the read's last day.
  int get last {
    return CalendarDates.dayNumber(read.last);
  }

  /// Answers both calls: the entries call with [entries] and the series
  /// call with [series].
  void answer({
    List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
    List<CalendarSeries<String>> series = const <CalendarSeries<String>>[],
  }) {
    this.entries.answer(entries);
    this.series?.answer(series);
  }

  /// Fails the entries call with [error].
  void fail(Object error) {
    entries.fail(error);
  }
}

/// The held reads of [source], each its entries call with the series call
/// given the same [CalendarZonedRead], in the order they were sent.
List<HeldRead> heldReadsOf(HeldSeriesCalls source) {
  return <HeldRead>[
    for (final call in source.reads)
      HeldRead(call, <ZonedCall<List<CalendarSeries<String>>>?>[
        for (final series in source.seriesReads)
          if (identical(series.read, call.read)) series,
      ].firstOrNull),
  ];
}

/// The last held read of [source].
HeldRead lastRead(HeldSeriesCalls source) {
  return heldReadsOf(source).last;
}

/// The days of [read], a [CalendarZonedRead], as plain dates.
({DateTime first, DateTime last}) daysOf(CalendarZonedRead read) {
  return (
    first: date(read.first.year, read.first.month, read.first.day),
    last: date(read.last.year, read.last.month, read.last.day),
  );
}

/// A daily rule declaring no `==`, so each of its series compares by its
/// other fields and the rule's identity.
final class OpaqueDaily extends CalendarRecurrenceRule {
  const OpaqueDaily();

  @override
  int? firstDayFrom(int first, int day) {
    return day < first ? first : day;
  }
}

/// The day number of 2027-01-14, the first day of the block of 32 days
/// numbered 651.
const int block651 = 20832;

/// The date of the day numbered [day].
DateTime dayOf(int day) {
  return CalendarDates.dateOfDayNumber(day);
}

/// A source answering within the call, on each read, ten daily series `s0`
/// to `s9` built anew, each of the payload counting the series reads
/// answered, or where [freshRules] is true of the payload "0" and a rule
/// built anew, so equal to the read before's only in what it makes, the
/// last read's in [answered]: from the read [keptFrom], if given, on, the
/// series the read before it answered; and first [night], if given. Each
/// answer leaves out the ids in [left], and titles each series it builds
/// [title], or by its id while that is null.
final class TenSeries {
  TenSeries({
    int? keptFrom,
    CalendarSeries<String>? night,
    bool freshRules = false,
  }) {
    source
      ..answersNow = true
      ..seriesOf = (read) {
        reads++;
        if (keptFrom != null && reads >= keptFrom) {
          return <CalendarSeries<String>>[
            for (final series in answered)
              if (!left.contains(series.id)) series,
          ];
        }
        return answered = <CalendarSeries<String>>[
          ?night?.copyWith(payload: "$reads"),
          for (var i = 0; i < 10; i++)
            if (!left.contains("s$i"))
              weekly(
                id: "s$i",
                first: date(2020, 1, 1),
                title: title,
                rule: freshRules ? OpaqueDaily() : const OpaqueDaily(),
              ).copyWith(payload: freshRules ? "0" : "$reads"),
        ];
      };
  }

  /// A store holding the [n] days before 2027-01-14, the first day of
  /// block 651, then that day, whose read answers each series as a new
  /// value, applying the announcements of [changes], if given.
  CachingCalendarStore<String> held([
    int n = 60,
    Stream<CalendarSourceChange<String>>? changes,
  ]) {
    final store = seriesStoreOf(source, changes: changes);
    store
      ..prefetch(dayOf(block651 - n), dayOf(block651 - 1))
      ..prefetch(dayOf(block651), dayOf(block651));
    return store;
  }

  final HeldZonedSeriesSource source = HeldZonedSeriesSource();

  /// The series reads answered.
  int reads = 0;

  /// The series the last read answered.
  List<CalendarSeries<String>> answered = <CalendarSeries<String>>[];

  /// The ids of the series each answer leaves out.
  final Set<String> left = <String>{};

  /// The title of each series an answer builds, its id while null.
  String? title;
}

/// A source answering within the call, on each read, the series
/// [series] holds.
HeldZonedSeriesSource scripted(List<CalendarSeries<String>> Function() series) {
  return HeldZonedSeriesSource()
    ..answersNow = true
    ..seriesOf = (read) {
      return series();
    };
}

/// A store over a source answering within the call from [script], with
/// the announcements of [changes], counting its notifications and keeping
/// its stale reports and the days of each read it sent.
final class Watched {
  Watched(List<CalendarSeries<String>> Function() script)
    : source = scripted(script) {
    store = seriesStoreOf(source, changes: changes.stream);
    store
      ..addListener(() {
        notifications++;
      })
      ..addStaleDaysListener((days) {
        stale.add("$days");
      });
    addTearDown(changes.close);
  }

  final HeldZonedSeriesSource source;
  final StreamController<CalendarSourceChange<String>> changes =
      StreamController<CalendarSourceChange<String>>.broadcast(sync: true);
  late final CachingCalendarStore<String> store;
  int notifications = 0;
  final List<String> stale = <String>[];

  /// The days of each read the store sent, in order.
  List<String> get reads {
    return <String>[for (final read in source.readsNow) "$read"];
  }
}

