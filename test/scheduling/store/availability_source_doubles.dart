/// The data source the availability source's tests read through,
/// [HeldAvailabilitySource], whose calls the tests answer by hand or which
/// answers within the call; the answer "such a store" reads,
/// [salonAvailability]: stylist A Monday to Friday 09:00 to 17:00, no hours
/// for B, and the calendar Monday to Saturday 08:00 to 20:00 with a holiday
/// on Wednesday 2026-04-22; and the policy and rules it is checked under,
/// [salonPolicy] and [salonRules], whose availability rule reads the
/// store's availability.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import '../policy/booking_doubles.dart';

/// One call a [HeldAvailabilitySource] received: its first and last device
/// day, and the [completer] the test answers it with.
final class HeldCall<A> {
  HeldCall(this.first, this.last);

  final DateTime first;

  final DateTime last;

  final Completer<A> completer = Completer<A>();

  /// Answers the call with [value].
  void answer(A value) {
    completer.complete(value);
  }

  /// Fails the call with [error].
  void fail(Object error) {
    completer.completeError(error);
  }
}

/// A data source that also answers availability: it records each `read`
/// in [reads] and each `readAvailability` in [availabilityReads], which
/// the test answers; while [answersNow] is true it answers both within the
/// call through [SynchronousFuture]s, from [entriesOf] and
/// [availabilityOf], recording each call in [readsNow] and
/// [availabilityReadsNow] instead. `readAvailability` throws
/// [availabilityThrown] within the call, recording nothing, while that is
/// set. [onRead] runs at each `read` before it answers. `replace` answers
/// its entry within the call; `create` and `delete` throw an
/// [UnimplementedError].
final class HeldAvailabilitySource
    implements CalendarDataSource<String>, CalendarAvailabilitySource {
  /// The `read` calls held for the test to answer, in the order they came.
  final List<HeldCall<List<CalendarEntry<String>>>> reads =
      <HeldCall<List<CalendarEntry<String>>>>[];

  /// The `readAvailability` calls held for the test to answer, in the order
  /// they came.
  final List<HeldCall<CalendarSourceAvailability>> availabilityReads =
      <HeldCall<CalendarSourceAvailability>>[];

  /// Whether both calls answer within the call.
  bool answersNow = false;

  /// The entries a `read` answered within the call answers.
  List<CalendarEntry<String>> Function(DateTime first, DateTime last)
  entriesOf = (first, last) {
    return <CalendarEntry<String>>[];
  };

  /// The availability a `readAvailability` answered within the call
  /// answers.
  CalendarSourceAvailability Function(DateTime first, DateTime last)
  availabilityOf = (first, last) {
    return salonAvailability();
  };

  /// The first and the last day of each `read` answered within the call.
  final List<(DateTime, DateTime)> readsNow = <(DateTime, DateTime)>[];

  /// The first and the last day of each `readAvailability` answered within
  /// the call.
  final List<(DateTime, DateTime)> availabilityReadsNow =
      <(DateTime, DateTime)>[];

  /// What `readAvailability` throws within the call while set.
  Object? availabilityThrown;

  /// Runs at each `read`, before it answers, while set.
  void Function()? onRead;

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    onRead?.call();
    if (answersNow) {
      readsNow.add((first, last));
      return SynchronousFuture<List<CalendarEntry<String>>>(
        entriesOf(first, last),
      );
    }
    final call = HeldCall<List<CalendarEntry<String>>>(first, last);
    reads.add(call);
    return call.completer.future;
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  ) {
    final thrown = availabilityThrown;
    if (thrown != null) {
      throw thrown;
    }
    if (answersNow) {
      availabilityReadsNow.add((first, last));
      return SynchronousFuture<CalendarSourceAvailability>(
        availabilityOf(first, last),
      );
    }
    final call = HeldCall<CalendarSourceAvailability>(first, last);
    availabilityReads.add(call);
    return call.completer.future;
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    return SynchronousFuture<CalendarEntry<String>>(entry);
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError("The availability tests create nothing.");
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError("The availability tests delete nothing.");
  }
}

/// Monday 2026-04-20, the first day of the week the tests read.
final DateTime monday = DateTime(2026, 4, 20);

/// Wednesday 2026-04-22, the calendar's holiday in [salonAvailability].
final DateTime wednesday = DateTime(2026, 4, 22);

/// Sunday 2026-04-26, the last day of the week the tests read.
final DateTime sunday = DateTime(2026, 4, 26);

/// Stylist A's hours in [salonAvailability]: Monday to Friday 09:00 to
/// 17:00, naming no zone.
CalendarAvailability salonHoursOfA({
  Iterable<CalendarDatedHours> dated = const <CalendarDatedHours>[],
}) {
  return CalendarAvailability(
    weekly: CalendarWeeklyHours.on(
      CalendarWeekdaySet.workweek,
      <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
    ),
    dated: dated,
  );
}

/// The calendar's hours in [salonAvailability]: Monday to Saturday 08:00
/// to 20:00 with a [CalendarHoliday] on 2026-04-22, naming no zone.
CalendarAvailability salonCalendarHours() {
  return CalendarAvailability(
    weekly: CalendarWeeklyHours.on(
      CalendarWeekdaySet.of(<int>[0, 1, 2, 3, 4, 5]),
      <CalendarDayHours>[CalendarDayHours(8 * 60, 20 * 60)],
    ),
    dated: <CalendarDatedHours>[CalendarHoliday(DateTime(2026, 4, 22))],
  );
}

/// "Such a store's" answer: A Monday to Friday 09:00 to 17:00, no entry for
/// B, and the calendar Monday to Saturday 08:00 to 20:00 with a
/// [CalendarHoliday] of 2026-04-22, none naming a zone. A's hours take
/// [dated] as their exceptions.
CalendarSourceAvailability salonAvailability({
  Iterable<CalendarDatedHours> dated = const <CalendarDatedHours>[],
}) {
  return CalendarSourceAvailability(
    resources: <CalendarResource, CalendarAvailability>{
      stylistA: salonHoursOfA(dated: dated),
    },
    calendar: salonCalendarHours(),
  );
}

/// The per-stylist policy with an availability rule that reads the
/// reader's availability and holds none of its own.
CalendarEditPolicy<String> salonPolicy() {
  return CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
    const NoResourceOverlapsPolicy<String, Stylist>(),
    CalendarAvailabilityRule<String>(fromReader: true),
  ]);
}

/// The rules of [salonPolicy] over the whole day, in 15-minute slots.
CalendarEditRules<String> salonRules() {
  return CalendarEditRules<String>(
    policy: salonPolicy(),
    hours: CalendarDayHours.allDay,
    slotMinutes: 15,
  );
}
