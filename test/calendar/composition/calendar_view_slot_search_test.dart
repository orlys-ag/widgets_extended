/// The calendar's slot search, `CalendarController.searchSlots`: the
/// default over the view's store, rules and clock, a host's own search
/// given as `CalendarView.slotSearch`, an unbound controller, and the reads
/// the default sends, never within the call, from a build included.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar/calendar.dart';

import '../../scheduling/policy/booking_doubles.dart';
import '../view_doubles.dart';

final DateTime monday = DateTime(2026, 4, 20);
final DateTime tuesday = DateTime(2026, 4, 21);

/// [hour]:[minute] on [day].
DateTime timeOn(DateTime day, int hour, [int minute = 0]) {
  return DateTime(day.year, day.month, day.day, hour, minute);
}

/// What the calendar's clock reads: Monday 2026-04-20 at 08:00.
DateTime mondayMorning() {
  return timeOn(monday, 8);
}

/// The per-resource policy and A's availability, Monday to Friday 09:00
/// to 17:00.
final CalendarEditPolicy<String> availabilityPolicy =
    CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      const NoResourceOverlapsPolicy<String, Stylist>(),
      CalendarAvailabilityRule<String>(
        resources: <CalendarResource, CalendarAvailability>{
          stylistA: CalendarAvailability(
            weekly: CalendarWeeklyHours.on(
              CalendarWeekdaySet.workweek,
              <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
            ),
          ),
        },
      ),
    ]);

/// A's query of 45 minutes from [from] over [days] days.
CalendarSlotQuery queryOfA(DateTime from, {int days = 7}) {
  return CalendarSlotQuery(
    length: const Duration(minutes: 45),
    resources: const <CalendarResource>[stylistA],
    from: from,
    days: days,
  );
}

/// A host's search that records each query and answers [slots].
final class RecordingSearch extends CalendarSlotSearch {
  RecordingSearch(this.slots);

  final List<CalendarSlot> slots;

  final List<CalendarSlotQuery> queries = <CalendarSlotQuery>[];

  @override
  Future<List<CalendarSlot>> searchSlots(CalendarSlotQuery query) {
    queries.add(query);
    return Future<List<CalendarSlot>>.value(slots);
  }
}

/// Pumps an editable Week of [store] on Monday, bound to [controller],
/// whose clock reads [mondayMorning] and marks Monday as today, under
/// [policy], asking [slotSearch], its header built by [headerBuilder].
Future<void> pumpWeek(
  WidgetTester tester,
  CalendarStore<String> store,
  CalendarController controller, {
  CalendarEditPolicy<String>? policy,
  CalendarSlotSearch? slotSearch,
  CalendarHeaderBuilder? headerBuilder,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: CalendarView<String>(
        store: store,
        controller: controller,
        editable: true,
        editPolicy: policy,
        slotSearch: slotSearch,
        clock: mondayMorning,
        today: monday,
        headerBuilder: headerBuilder,
      ),
    ),
  );
}

/// A controller on Week and Monday, disposed at the test's end.
CalendarController weekController() {
  final controller = CalendarController(
    view: CalendarViewKind.week,
    selectedDay: monday,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  testWidgets("SV1 with no slotSearch, searchSlots answers as the default "
      "search over the view's store, rules and clock", (tester) async {
    final store = MemoryCalendarStore<String>(
      entries: <CalendarEntry<String>>[
        CalendarEntry<String>(
          id: "a1",
          start: timeOn(monday, 9),
          end: timeOn(monday, 10),
          title: "a1",
          color: const Color(0xFF336699),
          payload: "a1",
          resources: <CalendarResource>{stylistA},
        ),
      ],
    );
    addTearDown(store.dispose);
    final controller = weekController();
    await pumpWeek(tester, store, controller, policy: availabilityPolicy);
    final query = queryOfA(monday);
    final slots = await controller.searchSlots(query);
    expect(slots, <CalendarSlot>[
      CalendarSlot(
        start: timeOn(monday, 10),
        end: timeOn(monday, 10, 45),
        resource: stylistA,
      ),
    ]);
    final direct = await CalendarStoreSlotSearch<String>(
      reader: store,
      rules: CalendarEditRules<String>(
        policy: availabilityPolicy,
        hours: store.hours,
        slotMinutes: CalendarDates.defaultSlotMinutes,
      ),
      now: () {
        return CalendarNow(time: mondayMorning(), today: monday);
      },
    ).searchSlots(query);
    expect(slots, direct);
  });

  testWidgets("SV2 searchSlots asks the view's slotSearch with the query it "
      "is given and answers what it answers", (tester) async {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    final answer = <CalendarSlot>[
      CalendarSlot(
        start: timeOn(tuesday, 14),
        end: timeOn(tuesday, 15),
        resource: stylistB,
      ),
    ];
    final search = RecordingSearch(answer);
    final controller = weekController();
    await pumpWeek(
      tester,
      store,
      controller,
      policy: availabilityPolicy,
      slotSearch: search,
    );
    final query = queryOfA(monday);
    final slots = await controller.searchSlots(query);
    expect(slots, answer);
    expect(search.queries, hasLength(1));
    expect(identical(search.queries.single, query), isTrue);
  });

  testWidgets("SV3 an unbound controller's search fails with a StateError; "
      "the default sends its read after the call, from a build too", (
    tester,
  ) async {
    final unbound = CalendarController();
    addTearDown(unbound.dispose);
    await expectLater(unbound.searchSlots(queryOfA(monday)), throwsStateError);

    final source = HeldReads();
    final store = CachingCalendarStore<String>(dataSource: source);
    addTearDown(store.dispose);
    final controller = weekController();
    await pumpWeek(tester, store, controller);
    // Setup sanity: the view read its week, which the test answers.
    expect(source.held, hasLength(1));
    final shownLast = source.held.single.last;
    source.held.single.answer.complete(const <CalendarEntry<String>>[]);
    await tester.pump();
    final nextWeek = CalendarDates.addDays(shownLast, 1);
    expect(store.isRead(shownLast), isTrue);
    expect(store.isRead(nextWeek), isFalse);

    final search = controller.searchSlots(queryOfA(nextWeek));
    search.ignore();
    expect(source.held, hasLength(1));
    await tester.pump();
    expect(source.held, hasLength(2));
    final read = source.held.last;
    expect(read.first.isAfter(nextWeek), isFalse);
    expect(
      read.last.isBefore(CalendarDates.addDays(nextWeek, 6)),
      isFalse,
    );

    // A header that searches as it builds sends nothing within its build.
    final sentInBuild = <int>[];
    await pumpWeek(
      tester,
      store,
      controller,
      headerBuilder: (context, details) {
        final before = source.held.length;
        controller
            .searchSlots(queryOfA(CalendarDates.addDays(nextWeek, 7)))
            .ignore();
        sentInBuild.add(source.held.length - before);
        return const SizedBox(height: 40.0);
      },
    );
    expect(sentInBuild, isNotEmpty);
    expect(sentInBuild, everyElement(0));
    expect(tester.takeException(), isNull);
    await tester.pump();
    // Setup sanity: the searches the builds started read the week after.
    expect(source.held.length, greaterThan(2));
  });
}
