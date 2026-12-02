/// The words of an entry form's schedule messages: each problem's member of
/// the kit strings, the calendar's All day word, and the day limit of the
/// rules the form's check applies.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_editor.dart'
    show scheduleEndErrorKey;
import 'package:widgets_extended/widgets_extended.dart';

import 'schedule_harness.dart';

/// The calendar's English strings with an All day word of their own.
final class WholeDayWords extends DefaultCalendarLocalizations {
  const WholeDayWords();

  @override
  String get allDay {
    return "Whole day";
  }
}

/// The kit's English strings with a lock message of their own.
final class HeldWords extends DefaultCalendarKitLocalizations {
  const HeldWords();

  @override
  String get scheduleLockedMessage {
    return "Held.";
  }
}

/// Fields of no widget, whose payload is the entry's.
final class BareFields extends CalendarEntryFormFields<String> {
  BareFields(super.session);

  @override
  String get payload {
    return session.entry.payload;
  }

  @override
  Map<Object, String> validate() {
    return const <Object, String>{};
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    return const <Widget>[];
  }
}

final class BareDelegate extends CalendarEntryFormDelegate<String> {
  const BareDelegate();

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return BareFields(session);
  }
}

void main() {
  testWidgets("EM1 a schedule problem's message takes the day limit it is "
      "given, the form giving its rules' limit, the calendar strings' All "
      "day word, and a kit strings subclass's override", (tester) async {
    expect(
      CalendarEntryForm.scheduleProblemMessage(
        const CalendarScheduleTooManyDays(),
        dayLimit: 366,
      ),
      "The item covers 1 to 366 days.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(
        const CalendarScheduleKindKept(),
        calendarStrings: const WholeDayWords(),
      ),
      "An item in progress keeps its Whole day setting.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(
        const CalendarScheduleLocked(),
        strings: const HeldWords(),
      ),
      "Held.",
    );

    // The form passes the day limit of the rules its check applies, here a
    // policy's limit of two days, for a draft over three.
    final store = MemoryCalendarStore<String>();
    addTearDown(store.dispose);
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800.0, 1400.0);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(splashFactory: NoSplash.splashFactory),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return Center(
                child: TextButton(
                  onPressed: () {
                    showCalendarEntryCreateForm<String>(
                      context,
                      store: store,
                      range: CalendarCreateRange(
                        start: at(9),
                        end: DateTime(2026, 4, 24, 10),
                      ),
                      payload: "",
                      color: noteColor,
                      delegate: const BareDelegate(),
                      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
                      policy: DayLimitPolicy<String>(2),
                      now: wednesdayStart,
                    );
                  },
                  child: const Text("Open"),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text("Open"));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(scheduleEndErrorKey)).data,
      "The item covers 1 to 2 days.",
    );
  });
}
