/// What an entry's form takes from its host: the defaults of the form's
/// fields and of its delegate, its delete's and its move's wording among
/// them.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:widgets_extended/calendar_kit/foundation/calendar_entry_form_delegate.dart'
    show calendarEntryFormSessionOf;
import 'package:widgets_extended/widgets_extended.dart';

const Color placeColor = Color(0xFF225588);

/// Fields that override only what a fields object must: a payload, one
/// field's message and no widgets.
final class PlainFields extends CalendarEntryFormFields<String> {
  PlainFields(super.session);

  @override
  String get payload {
    return "Harbour room";
  }

  @override
  Map<Object, String> validate() {
    return const <Object, String>{"place": "Pick a real place."};
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    return const <Widget>[];
  }
}

/// A delegate that overrides only [refusalOf], refusing a [StateError]
/// with a message.
final class RefusingDelegate extends CalendarEntryFormDelegate<String> {
  const RefusingDelegate();

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return PlainFields(session);
  }

  @override
  CalendarEntryFormRefusal? refusalOf(Object error) {
    if (error is StateError) {
      return const CalendarEntryFormRefusal(message: "Refused here.");
    }
    return null;
  }
}

/// A delegate that overrides only what it must, [createFields].
final class PlainDelegate extends CalendarEntryFormDelegate<String> {
  const PlainDelegate();

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return PlainFields(session);
  }
}

void main() {
  test("DG1 a fields object that overrides only what it must answers the "
      "defaults, and a delegate that overrides only refusalOf answers a "
      "failed delete with its message", () {
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    final entry = CalendarEntry<String>(
      id: "a",
      start: DateTime(2026, 4, 22, 9),
      end: DateTime(2026, 4, 22, 10),
      title: "Review",
      color: placeColor,
      payload: "Review",
    );
    final session = calendarEntryFormSessionOf<String>(
      store: () {
        return store;
      },
      entry: entry,
      readOnly: false,
      locked: () {
        return false;
      },
      strings: () {
        return const DefaultCalendarKitLocalizations();
      },
      theme: () {
        return CalendarKitThemeData.builtIn;
      },
      messageOf: (field) {
        return null;
      },
      field: (field, focusNode, child) {
        return child;
      },
      fieldEdited: (field) {},
      changed: () {},
      kindChanged: () {},
    );
    final fields = const RefusingDelegate().createFields(session);
    addTearDown(fields.dispose);

    expect(fields.color, placeColor);
    expect(fields.kindLabel, isNull);
    expect(fields.scheduleOptions, CalendarScheduleOptions.standard);
    expect(fields.validateField("place"), "Pick a real place.");
    expect(fields.validateField("owner"), isNull);
    const messages = <String, String>{"start": "Too early."};
    final check = CalendarScheduleCheck<String>(
      schedule: CalendarSchedule.of(entry.start, entry.end, isAllDay: false),
      rules: CalendarEditRules<String>(
        policy: const UnrestrictedEditPolicy<String>(),
        hours: CalendarDayHours.allDay,
        slotMinutes: 15,
      ),
      now: CalendarNow(time: entry.start, today: entry.start),
      others: const <CalendarEntry<String>>[],
      entry: entry,
    );
    expect(fields.scheduleMessagesOf(check, messages), same(messages));

    const delegate = RefusingDelegate();
    expect(delegate.deleteFailureMessageOf(StateError("no")), "Refused here.");
    expect(delegate.deleteFailureMessageOf(ArgumentError("no")), isNull);
  });

  test("DG2 a delegate that overrides only refusalOf answers a failed "
      "move with its message, and one that overrides nothing answers "
      "null", () {
    const refusing = RefusingDelegate();
    expect(refusing.moveFailureMessageOf(StateError("no")), "Refused here.");
    expect(refusing.moveFailureMessageOf(ArgumentError("no")), isNull);
    const plain = PlainDelegate();
    expect(plain.moveFailureMessageOf(StateError("no")), isNull);
  });
}
