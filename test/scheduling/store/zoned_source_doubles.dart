/// The zoned data sources the zoned store's tests read and write through:
/// [HeldZonedSource], whose reads the tests answer by hand or which answers
/// within the call, and [HeldZonedAvailabilitySource], which answers
/// availability too; and the sources of both clocks a store refuses,
/// [ZonedWithDeviceAvailability] and [DeviceWithZonedAvailability].
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:widgets_extended/scheduling/scheduling.dart';

import 'availability_source_doubles.dart';

/// One read call a zoned source received: the [read] it was given, and the
/// [completer] the test answers it with.
final class ZonedCall<A> {
  ZonedCall(this.read);

  final CalendarZonedRead read;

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

/// A zoned data source: it records each `read` in [reads], which the test
/// answers; while [answersNow] is true it answers within the call through a
/// [SynchronousFuture], from [entriesOf], recording the read in [readsNow]
/// instead; and while [readThrown] is set, `read` throws it within the
/// call, recording nothing. It records each entry `create` and `replace`
/// receive in [created] and [replaced], and each id `delete` receives in
/// [deleted], and answers each write within the call, a create under the
/// id `c<n>`, its n counting the creates from 1; while [holdsWrites] is
/// true it holds the write's call in [heldWrites] or [heldDeletes] for the
/// test to answer instead.
class HeldZonedSource implements CalendarZonedDataSource<String> {
  /// The `read` calls held for the test to answer, in the order they came.
  final List<ZonedCall<List<CalendarEntry<String>>>> reads =
      <ZonedCall<List<CalendarEntry<String>>>>[];

  /// Whether `read` answers within the call.
  bool answersNow = false;

  /// The entries a `read` answered within the call answers.
  List<CalendarEntry<String>> Function(CalendarZonedRead read) entriesOf =
      (read) {
        return <CalendarEntry<String>>[];
      };

  /// Each read answered within the call.
  final List<CalendarZonedRead> readsNow = <CalendarZonedRead>[];

  /// What `read` throws within the call while set.
  Object? readThrown;

  /// Each entry `create` received, in order.
  final List<CalendarEntry<String>> created = <CalendarEntry<String>>[];

  /// Each entry `replace` received, in order.
  final List<CalendarEntry<String>> replaced = <CalendarEntry<String>>[];

  /// Each id `delete` received, in order.
  final List<String> deleted = <String>[];

  /// Whether the writes wait for the test to answer them.
  bool holdsWrites = false;

  /// The `create` and `replace` calls held while [holdsWrites], in order.
  final List<Completer<CalendarEntry<String>>> heldWrites =
      <Completer<CalendarEntry<String>>>[];

  /// The `delete` calls held while [holdsWrites], in order.
  final List<Completer<void>> heldDeletes = <Completer<void>>[];

  int _creates = 0;

  /// Every call the source received, of either kind.
  int get calls {
    return reads.length +
        readsNow.length +
        created.length +
        replaced.length +
        deleted.length;
  }

  @override
  Future<List<CalendarEntry<String>>> read(CalendarZonedRead read) {
    final thrown = readThrown;
    if (thrown != null) {
      throw thrown;
    }
    if (answersNow) {
      readsNow.add(read);
      return SynchronousFuture<List<CalendarEntry<String>>>(entriesOf(read));
    }
    final call = ZonedCall<List<CalendarEntry<String>>>(read);
    reads.add(call);
    return call.completer.future;
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    created.add(draft);
    _creates++;
    return _written(draft.copyWith(id: "c$_creates"));
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    replaced.add(entry);
    return _written(entry);
  }

  @override
  Future<void> delete(String id) {
    deleted.add(id);
    if (holdsWrites) {
      final call = Completer<void>();
      heldDeletes.add(call);
      return call.future;
    }
    return SynchronousFuture<void>(null);
  }

  /// [answer] within the call, or a held call's future while [holdsWrites].
  Future<CalendarEntry<String>> _written(CalendarEntry<String> answer) {
    if (holdsWrites) {
      final call = Completer<CalendarEntry<String>>();
      heldWrites.add(call);
      return call.future;
    }
    return SynchronousFuture<CalendarEntry<String>>(answer);
  }
}

/// A [HeldZonedSource] that also answers availability: it records each
/// `readAvailability` in [availabilityReads], which the test answers; while
/// [answersNow] is true it answers within the call, from [availabilityOf],
/// recording the read in [availabilityReadsNow] instead.
class HeldZonedAvailabilitySource extends HeldZonedSource
    implements CalendarZonedAvailabilitySource {
  /// The `readAvailability` calls held for the test to answer, in the order
  /// they came.
  final List<ZonedCall<CalendarSourceAvailability>> availabilityReads =
      <ZonedCall<CalendarSourceAvailability>>[];

  /// The availability a `readAvailability` answered within the call
  /// answers.
  CalendarSourceAvailability Function(CalendarZonedRead read) availabilityOf =
      (read) {
        return salonAvailability();
      };

  /// Each availability read answered within the call.
  final List<CalendarZonedRead> availabilityReadsNow = <CalendarZonedRead>[];

  @override
  int get calls {
    return super.calls + availabilityReads.length + availabilityReadsNow.length;
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(CalendarZonedRead read) {
    if (answersNow) {
      availabilityReadsNow.add(read);
      return SynchronousFuture<CalendarSourceAvailability>(
        availabilityOf(read),
      );
    }
    final call = ZonedCall<CalendarSourceAvailability>(read);
    availabilityReads.add(call);
    return call.completer.future;
  }
}

/// A zoned source that is also an availability source of the device's
/// clock.
final class ZonedWithDeviceAvailability extends HeldZonedSource
    implements CalendarAvailabilitySource {
  @override
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  ) {
    throw UnimplementedError("A refused source is never read.");
  }
}

/// A device-clock source that is also a zoned availability source.
final class DeviceWithZonedAvailability
    implements CalendarDataSource<String>, CalendarZonedAvailabilitySource {
  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    throw UnimplementedError("A refused source is never read.");
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(CalendarZonedRead read) {
    throw UnimplementedError("A refused source is never read.");
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    throw UnimplementedError("A refused source is never written.");
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    throw UnimplementedError("A refused source is never written.");
  }

  @override
  Future<void> delete(String id) {
    throw UnimplementedError("A refused source is never written.");
  }
}
