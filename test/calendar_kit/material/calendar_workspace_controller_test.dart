/// The workspace's controller: its two constructors and what each makes,
/// sets and disposes, its notifies at a settings change alone, the edit
/// policy it makes once per settings value, and its create on the
/// selected day where no workspace shows it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

import '../../scheduling/zones.dart';
import 'schedule_harness.dart';
import 'workspace_harness.dart';

/// A policy of no value equality, allowing everything, made by the call
/// [serial] of a policy function.
final class OpenPolicy extends CalendarEditPolicy<String> {
  const OpenPolicy(this.serial);

  final int serial;
}

/// A thrown error of the tests'.
final class PolicyBroke implements Exception {
  const PolicyBroke();
}

/// The hours from [start] to [end] o'clock.
CalendarDayHours hoursOf(int start, int end) {
  return CalendarDayHours(start * 60, end * 60);
}

void main() {
  setUpAll(ensureZones);

  testWidgets("WC1 the store constructor sets the store's hours to the "
      "settings', notifying a listener of the store only where they "
      "differ, answers the store, the settings and their policy, and "
      "disposes its calendar and zones but never the store", (tester) async {
    final store = MemoryCalendarStore<String>(hours: hoursOf(8, 18));
    addTearDown(store.dispose);
    var notifies = 0;
    void counted() {
      notifies++;
    }

    store.addListener(counted);
    final settings = workspaceSettings.copyWith(hours: hoursOf(9, 17));
    final controller = CalendarWorkspaceController<String>(
      store: store,
      settings: settings,
    );
    expect(store.hours, hoursOf(9, 17));
    expect(notifies, 1);
    expect(controller.store, same(store));
    expect(controller.settings, settings);
    expect(controller.editPolicy, settings.editPolicyFor<String>());

    // Hours equal to the store's set nothing, so they notify nothing.
    final again = CalendarWorkspaceController<String>(
      store: store,
      settings: settings,
    );
    expect(notifies, 1);
    again.dispose();
    store.removeListener(counted);

    controller.dispose();
    store.addListener(counted);
    store.removeListener(counted);
    expect(() {
      controller.calendar.addListener(counted);
    }, throwsA(isA<FlutterError>()));
    expect(() {
      controller.zones.addListener(counted);
    }, throwsA(isA<FlutterError>()));
  });

  testWidgets("WC2 the caching constructor makes a caching store over the "
      "data source, of the read-ahead, zone and hours given, applying the "
      "changes announced, and disposes it", (tester) async {
    final lima = tz.getLocation("America/Lima");
    final source = NoteSource();
    final changes = StreamController<CalendarSourceChange<String>>();
    addTearDown(changes.close);
    final settings = workspaceSettings.copyWith(hours: hoursOf(9, 17));
    final controller = CalendarWorkspaceController<String>.caching(
      dataSource: source,
      changes: changes.stream,
      zone: lima,
      settings: settings,
    );
    final store = controller.store;
    expect(store, isA<CachingCalendarStore<String>>());
    expect((store as CachingCalendarStore<String>).readAhead, 2);
    expect(store.zone, same(lima));
    expect(store.hours, hoursOf(9, 17));

    store.show(wednesday, wednesday);
    await tester.pump();
    expect(source.reads, isNotEmpty);
    final put = note("p", "Put", at(9), at(10));
    changes.add(CalendarEntryPut<String>(put));
    await tester.pump();
    expect(store.storedEntry("p"), isNotNull);

    controller.dispose();
    expect(() {
      store.addListener(() {});
    }, throwsA(isA<FlutterError>()));

    final none = CalendarWorkspaceController<String>.caching(
      dataSource: NoteSource(),
      readAhead: 0,
    );
    expect((none.store as CachingCalendarStore<String>).readAhead, 0);
    none.dispose();
    expect(() {
      CalendarWorkspaceController<String>.caching(
        dataSource: NoteSource(),
        readAhead: -1,
      );
    }, throwsArgumentError);
  });

  testWidgets("WC3 the settings notify once at a change, after the store "
      "holds their hours, and nothing at equal settings, which leave the "
      "store's hours alone", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    final heard = <CalendarDayHours>[];
    controller.addListener(() {
      heard.add(store.hours);
    });

    store.hours = hoursOf(7, 19);
    controller.settings = workspaceSettings.copyWith();
    expect(heard, isEmpty);
    expect(store.hours, hoursOf(7, 19));

    final changed = workspaceSettings.copyWith(hours: hoursOf(10, 16));
    controller.settings = changed;
    expect(heard, <CalendarDayHours>[hoursOf(10, 16)]);
    expect(store.hours, hoursOf(10, 16));
    expect(controller.editPolicy, changed.editPolicyFor<String>());
  });

  testWidgets("WC4 the policy function runs once per settings value, its "
      "answer kept; its throw goes on and changes nothing, from the setter "
      "and from each constructor", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    var calls = 0;
    final controller = controllerOf(
      store,
      editPolicyOf: (settings) {
        calls++;
        if (settings.slotMinutes == 60) {
          throw const PolicyBroke();
        }
        return OpenPolicy(calls);
      },
    );
    expect(calls, 1);
    final policy = controller.editPolicy;
    expect(identical(controller.editPolicy, policy), isTrue);
    controller.settings = workspaceSettings.copyWith();
    expect(calls, 1);
    expect(identical(controller.editPolicy, policy), isTrue);

    final other = workspaceSettings.copyWith(snapMinutes: 5);
    controller.settings = other;
    expect(calls, 2);
    expect(identical(controller.editPolicy, policy), isFalse);

    var notifies = 0;
    controller.addListener(() {
      notifies++;
    });
    final kept = controller.editPolicy;
    expect(() {
      controller.settings = other.copyWith(
        slotMinutes: 60,
        hours: hoursOf(9, 17),
      );
    }, throwsA(isA<PolicyBroke>()));
    expect(controller.settings, other);
    expect(identical(controller.editPolicy, kept), isTrue);
    expect(store.hours, other.hours);
    expect(notifies, 0);

    CalendarEditPolicy<String> broken(CalendarSettings settings) {
      throw const PolicyBroke();
    }

    final untouched = MemoryCalendarStore<String>(hours: hoursOf(7, 19));
    addTearDown(untouched.dispose);
    expect(() {
      CalendarWorkspaceController<String>(
        store: untouched,
        settings: workspaceSettings,
        editPolicyOf: broken,
      );
    }, throwsA(isA<PolicyBroke>()));
    expect(untouched.hours, hoursOf(7, 19));
    expect(() {
      CalendarWorkspaceController<String>.caching(
        dataSource: NoteSource(),
        editPolicyOf: broken,
      );
    }, throwsA(isA<PolicyBroke>()));
  });

  testWidgets("WC5 a create asked where no workspace shows the controller "
      "asks nothing, and the calendar's controller takes the view and the "
      "day given", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    final unbound = CalendarWorkspaceController<String>(store: store);
    addTearDown(unbound.dispose);
    expect(unbound.createOnSelectedDay(), isNull);

    final given = CalendarWorkspaceController<String>(
      store: store,
      view: CalendarViewKind.week,
      selectedDay: wednesday,
    );
    addTearDown(given.dispose);
    expect(given.calendar.view, CalendarViewKind.week);
    expect(given.calendar.selectedDay, wednesday);
  });
}
