/// The creates a day asks the edit rules for, as Month's long press and
/// `CalendarController.createOn` ask them: under `NoOverlapsPolicy` a day
/// the store has not read is refused as unread.
library;

import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar/views/create_details.dart';
import 'package:widgets_extended/scheduling/dates/calendar_dates.dart';
import 'package:widgets_extended/scheduling/policy/booking.dart';
import 'package:widgets_extended/scheduling/policy/edit_policy.dart';
import 'package:widgets_extended/scheduling/policy/edit_rules.dart';
import 'package:widgets_extended/scheduling/policy/schedule_problem.dart';
import 'package:widgets_extended/scheduling/store/caching_calendar_store.dart';

import '../view_doubles.dart';

void main() {
  test("CD1 under NoOverlapsPolicy, a day's create over a caching store "
      "whose read of the shown Monday is held is refused as that unread "
      "day alone", () {
    final monday = DateTime(2026, 12, 7);
    final source = HeldReads();
    final store = CachingCalendarStore<String>(
      dataSource: source,
      readAhead: 0,
    );
    addTearDown(store.dispose);
    store.show(monday, DateTime(2026, 12, 13));
    // Setup sanity: the read of the shown week is held, and the Monday
    // unread.
    expect(source.held, hasLength(1));
    expect(store.isRead(monday), isFalse);
    final rules = CalendarEditRules<String>(
      policy: const NoOverlapsPolicy<String>(),
      hours: CalendarDayHours.allDay,
      slotMinutes: 15,
    );
    final create = dayCreateOf<String>(
      rules,
      monday,
      CalendarNow(time: DateTime(2026, 11, 30, 7), today: DateTime(2026, 11, 30)),
      store: store,
      globalRect: Rect.zero,
    );
    expect(create, isA<DayCreateRefused>());
    expect(
      (create as DayCreateRefused).refusal.problems,
      <CalendarScheduleProblem>[CalendarScheduleUnreadDays(monday, monday)],
    );
  }, skip: true);
}
