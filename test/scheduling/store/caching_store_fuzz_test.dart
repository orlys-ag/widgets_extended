/// A differential fuzz of [CachingCalendarStore] against the data source
/// [FuzzRun] models. Each configuration runs `FUZZ_RUNS` seeds from
/// `FUZZ_SEED`, which a long run raises with `--dart-define`, as
/// `--dart-define=FUZZ_RUNS=1500`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import 'caching_store_model.dart';

const int _runs = int.fromEnvironment("FUZZ_RUNS", defaultValue: 100);
const int _firstSeed = int.fromEnvironment("FUZZ_SEED", defaultValue: 1);

/// The store over [source]: on its zone's clock over a zoned source
/// ([FuzzOptions.zonedSource]), and otherwise on the device's, reading its
/// availability where it answers one ([FuzzOptions.availability]) and its
/// series where it holds them ([FuzzOptions.series]).
CalendarStore<String> _cachingStore(
  FuzzSource source,
  Stream<CalendarSourceChange<String>> changes,
  Location? zone,
  int readAhead,
) {
  if (source.run.options.zonedSource) {
    return CachingCalendarStore<String>.zoned(
      dataSource: zonedSourceOf(source),
      zone: zone!,
      changes: changes,
      readAhead: readAhead,
    );
  }
  return CachingCalendarStore<String>(
    dataSource: source,
    changes: changes,
    zone: zone,
    readAhead: readAhead,
  );
}

/// The problems of the first divergent runs of [summary], for a failure's
/// reason.
String _divergence(FuzzSummary summary) {
  final buffer = StringBuffer(summary);
  for (final run in summary.divergent.values.take(3)) {
    buffer.writeln("seed ${run.seed}:");
    for (final problem in run.problems.take(4)) {
      buffer.writeln("  $problem");
    }
  }
  return buffer.toString();
}

FuzzSummary _fuzz(FuzzOptions options) {
  return runFuzz(
    _cachingStore,
    firstSeed: _firstSeed,
    runs: _runs,
    options: options,
    keepRuns: true,
  );
}

void main() {
  test("with every kind of announcement, the store agrees with the source "
      "on every seed", () {
    final summary = _fuzz(const FuzzOptions());
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("with its own writes unannounced and writes racing reads, the store "
      "agrees with the source on every seed", () {
    final summary = _fuzz(const FuzzOptions(streamMode: 3, focus: true));
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("with answers and announcements within the call, reads served late "
      "and zone changes, the store agrees with the source on every seed", () {
    final summary = _fuzz(
      const FuzzOptions(
        lateServe: true,
        announceWithin: true,
        zoneFocus: true,
        syncAnswers: true,
      ),
    );
    for (final path in <String>[
      "path:read-answered-within",
      "path:write-answered-within",
      "path:announced-within",
      "path:late-serve-changed",
      "path:zone-change-with-writes",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("over a zoned source holding and answering its entries in several "
      "zones, with every kind of announcement, the store agrees with the "
      "source on every seed", () {
    final summary = _fuzz(const FuzzOptions(zonedSource: true));
    for (final path in <String>[
      "path:answered-in-another-zone",
      "path:device-zone-refused",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("over a zoned source, with answers and announcements within the "
      "call, reads served late, writes racing reads and zone changes, the "
      "store agrees with the source on every seed", () {
    final summary = _fuzz(
      const FuzzOptions(
        zonedSource: true,
        lateServe: true,
        announceWithin: true,
        zoneFocus: true,
        syncAnswers: true,
        focus: true,
      ),
    );
    for (final path in <String>[
      "path:read-answered-within",
      "path:write-answered-within",
      "path:late-serve-changed",
      "path:zone-change-with-writes",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("over a source of availability on the device's clock, with every "
      "kind of announcement, the store agrees with the source on its entries "
      "and its availability on every seed", () {
    final summary = _fuzz(const FuzzOptions(availability: true));
    for (final path in <String>[
      "path:availability-changed",
      "path:read-awaits-its-other-call",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("over a zoned source of availability, with answers within the call, "
      "reads served late, writes racing reads and zone changes, the store "
      "agrees with the source on its entries and its availability on every "
      "seed", () {
    final summary = _fuzz(
      const FuzzOptions(
        availability: true,
        zonedSource: true,
        lateServe: true,
        announceWithin: true,
        zoneFocus: true,
        syncAnswers: true,
        focus: true,
      ),
    );
    for (final path in <String>[
      "path:availability-changed",
      "path:availability-answered-within",
      "path:read-awaits-its-other-call",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("over a series source, whose series other clients put, change and "
      "remove and the store writes by scope and by occurrence, with every "
      "change announced, mostly as puts and removals, a share of its series "
      "reads answering new values of no value equality, the store agrees "
      "with the source on every seed", () {
    final summary = _fuzz(
      const FuzzOptions(
        zonedSource: true,
        series: true,
        streamMode: 0,
        opaqueSeries: true,
      ),
    );
    for (final path in <String>[
      "path:series-put-new",
      "path:series-changed",
      "path:series-removed",
      "path:series-read-answers-another",
      "path:series-answer-differs",
      "path:series-write-answered",
      "path:series-lock-refused",
      "path:occurrence-write",
      "path:series-answer-opaque",
      "path:series-reowed-kept",
      "path:series-open-unread-shown",
      "path:series-derived-in-read",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("over a series source, calls on blocks no read derived: one call in "
      "three runs with no snapshot or check around it, and the store agrees "
      "with the source on every seed", () {
    final summary = _fuzz(
      const FuzzOptions(
        zonedSource: true,
        series: true,
        streamMode: 0,
        opaqueSeries: true,
        skipSnaps: true,
      ),
    );
    expect(
      summary.counts["path:series-derived-by-call"],
      greaterThan(0),
      reason: "path:series-derived-by-call",
    );
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("over a series source, whose series other clients put, change and "
      "remove and the store writes by scope and by occurrence, with every "
      "change announced, mostly as puts and removals, a share of its series "
      "reads answering new values of no value equality, the store agrees "
      "with the source on every seed, reaching two kept values", () {
    final summary = _fuzz(
      const FuzzOptions(
        zonedSource: true,
        series: true,
        streamMode: 0,
        opaqueSeries: true,
      ),
    );
    for (final path in <String>[
      "path:series-put-new",
      "path:series-changed",
      "path:series-removed",
      "path:series-read-answers-another",
      "path:series-answer-differs",
      "path:series-write-answered",
      "path:series-lock-refused",
      "path:occurrence-write",
      "path:series-answer-opaque",
      "path:series-reowed-kept",
      "path:series-open-unread-shown",
      "path:series-derived-in-read",
      "path:series-superseded-twice",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, skip: true, timeout: const Timeout(Duration(minutes: 10)));

  test("over a series source, calls on blocks no read derived: one call in "
      "three runs with no snapshot or check around it, and the store agrees "
      "with the source on every seed, reaching two kept values", () {
    final summary = _fuzz(
      const FuzzOptions(
        zonedSource: true,
        series: true,
        streamMode: 0,
        opaqueSeries: true,
        skipSnaps: true,
      ),
    );
    for (final path in <String>[
      "path:series-derived-by-call",
      "path:series-superseded-twice",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, skip: true, timeout: const Timeout(Duration(minutes: 10)));

  test("over a series source answering availability, with answers within "
      "the call, reads served late, writes racing reads and zone changes, "
      "the store agrees with the source on every seed", () {
    final summary = _fuzz(
      const FuzzOptions(
        zonedSource: true,
        series: true,
        availability: true,
        lateServe: true,
        announceWithin: true,
        zoneFocus: true,
        syncAnswers: true,
        focus: true,
      ),
    );
    for (final path in <String>[
      "path:series-answered-within",
      "path:series-write-answered",
      "path:write-answered-within",
    ]) {
      expect(summary.counts[path], greaterThan(0), reason: path);
    }
    expect(summary.problemSeeds.keys, isEmpty, reason: _divergence(summary));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test("the model finds stale days in a store whose source announces "
      "nothing", () {
    final summary = runFuzz(
      _cachingStore,
      firstSeed: _firstSeed,
      runs: 20,
      options: const FuzzOptions(dropAnnouncements: true),
    );
    expect(summary.problemSeeds.keys, contains("stale-shown-fresh"));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
