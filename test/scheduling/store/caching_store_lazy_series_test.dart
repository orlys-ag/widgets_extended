/// The cost of the caching store's series reads over a series source: a
/// read answering a series otherwise than `==` to the store's copy costs
/// the expansion of its own days, whatever the days the store holds.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/scheduling/entries/calendar_series.dart'
    show debugOccurrenceBuildCount;
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../zones.dart';
import 'series_source_doubles.dart';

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
/// answered, the last read's in [answered].
final class TenSeries {
  TenSeries() {
    source
      ..answersNow = true
      ..seriesOf = (read) {
        reads++;
        return answered = <CalendarSeries<String>>[
          for (var i = 0; i < 10; i++)
            weekly(
              id: "s$i",
              first: date(2020, 1, 1),
              rule: const OpaqueDaily(),
            ).copyWith(payload: "$reads"),
        ];
      };
  }

  final HeldZonedSeriesSource source = HeldZonedSeriesSource();

  /// The series reads answered.
  int reads = 0;

  /// The series the last read answered.
  List<CalendarSeries<String>> answered = <CalendarSeries<String>>[];
}

void main() {
  ensureZones();

  test("CSL1 a one-day read answering ten series as new values costs its "
      "own days whatever the days held", () {
    final rises = <int>[];
    final held =
        <({TenSeries ten, CachingCalendarStore<String> store, int n})>[];
    for (final n in <int>[60, 600, 1800]) {
      final ten = TenSeries();
      final store = seriesStoreOf(ten.source);
      store.prefetch(dayOf(block651 - n), dayOf(block651 - 1));
      expect(ten.source.seriesReadsNow, hasLength(1));
      final before = debugOccurrenceBuildCount;
      store.prefetch(dayOf(block651), dayOf(block651));
      rises.add(debugOccurrenceBuildCount - before);
      expect(ten.source.seriesReadsNow, hasLength(2));
      held.add((ten: ten, store: store, n: n));
    }
    expect(rises, <int>[10, 10, 10]);
    for (final (:ten, :store, :n) in held) {
      for (var day = block651 - n; day <= block651; day++) {
        final shown = store.entriesBetween(dayOf(day), dayOf(day));
        expect(shown, hasLength(10), reason: "day $day of $n held");
        for (final one in shown) {
          expect(one.entry.payload, "2", reason: "day $day of $n held");
        }
      }
      for (var i = 0; i < 10; i++) {
        expect(store.storedSeries("s$i"), same(ten.answered[i]));
      }
    }

    final ten = TenSeries();
    final store = seriesStoreOf(ten.source);
    store.prefetch(dayOf(block651 - 60), dayOf(block651 - 2));
    final before = debugOccurrenceBuildCount;
    store.prefetch(dayOf(block651 - 1), dayOf(block651 - 1));
    expect(debugOccurrenceBuildCount - before, 10);
  }, skip: true);
}
