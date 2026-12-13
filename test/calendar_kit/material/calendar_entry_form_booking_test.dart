/// The kit under resources and booking rules: the entry form books and
/// checks a draft's resources against the store and keeps a stored entry's
/// through Save, hands the rules' warnings to its fields, checks again at
/// a store change a rule's range sees, and names the module's booking
/// refusals, among them those of the availability a caching store reads
/// from its data source; the workspace passes its create resources to the
/// calendar and the create form, and its slot search to the calendar, and
/// hands a written move's warnings to its host.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/calendar_kit/material/calendar_schedule_editor.dart'
    show scheduleEndErrorKey, scheduleStartErrorKey;
import 'package:widgets_extended/widgets_extended.dart';

import '../../calendar/view_doubles.dart';
import '../../scheduling/policy/booking_doubles.dart';
import '../../scheduling/store/availability_source_doubles.dart'
    show HeldAvailabilitySource, HeldCall, salonHoursOfA;
import '../../scheduling/zones.dart' show ensureZones;
import 'schedule_driver.dart';
import 'schedule_harness.dart';
import 'workspace_harness.dart';

/// Thursday, April 23 2026, the day after the workspace clock's.
final DateTime thursday = DateTime(2026, 4, 23);

/// [hour]:[minute] on [day].
DateTime dayAt(DateTime day, int hour, [int minute = 0]) {
  return DateTime(day.year, day.month, day.day, hour, minute);
}

/// The resources of the tests' A and B.
final Set<CalendarResource> onA = <CalendarResource>{stylistA};
final Set<CalendarResource> onB = <CalendarResource>{stylistB};

/// The per-resource policy over stylists.
const NoResourceOverlapsPolicy<String, Stylist> perStylist =
    NoResourceOverlapsPolicy<String, Stylist>();

/// A timed entry [id] titled [title] from [start] to [end] booked on
/// [resources], whose payload is its title.
CalendarEntry<String> booked(
  String id,
  String title,
  DateTime start,
  DateTime end,
  Set<CalendarResource> resources,
) {
  return CalendarEntry<String>(
    id: id,
    start: start,
    end: end,
    title: title,
    color: noteColor,
    payload: title,
    resources: resources,
  );
}

/// A problem the form has no message of its own for.
final class _Unnamed extends CalendarScheduleProblem {
  const _Unnamed();

  @override
  bool get atEnd {
    return false;
  }
}

/// A slot search answering [slots] to every query.
final class FixedSearch extends CalendarSlotSearch {
  const FixedSearch(this.slots);

  final List<CalendarSlot> slots;

  @override
  Future<List<CalendarSlot>> searchSlots(CalendarSlotQuery query) {
    return Future<List<CalendarSlot>>.value(slots);
  }
}

/// The kit's English strings with booking messages of their own.
final class BookingWords extends DefaultCalendarKitLocalizations {
  const BookingWords();

  @override
  String scheduleBufferRefusedMessage(String title) {
    return "Keep clear of $title.";
  }

  @override
  String scheduleCapacityRefusedMessage(int capacity) {
    return "Full at $capacity.";
  }

  @override
  String get scheduleUnreadDaysMessage {
    return "Not loaded.";
  }
}

/// The kit's English strings with availability and booking window
/// messages of their own.
final class AvailabilityWords extends DefaultCalendarKitLocalizations {
  const AvailabilityWords();

  @override
  String get scheduleUnavailableMessage {
    return "Busy then.";
  }

  @override
  String get scheduleClosedMessage {
    return "Closed then.";
  }

  @override
  String scheduleTooSoonMessage(int minutes) {
    return "Wait $minutes minutes.";
  }

  @override
  String scheduleTooFarMessage(int days) {
    return "Within $days days.";
  }
}

/// Monday to Friday, 09:00 to 17:00.
final CalendarAvailability workweek = CalendarAvailability(
  weekly: CalendarWeeklyHours.on(
    CalendarWeekdaySet.workweek,
    <CalendarDayHours>[CalendarDayHours(9 * 60, 17 * 60)],
  ),
);

/// Fields of no widget, whose payload is the entry's, recording in
/// [checks] each check the form hands [scheduleMessagesOf].
final class RecordingFields extends CalendarEntryFormFields<String> {
  RecordingFields(super.session, this.checks);

  final List<CalendarScheduleCheck<String>> checks;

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

  @override
  Map<String, String> scheduleMessagesOf(
    CalendarScheduleCheck<String> check,
    Map<String, String> messages,
  ) {
    checks.add(check);
    return messages;
  }
}

/// A delegate of [RecordingFields], which record into [checks].
final class RecordingDelegate extends CalendarEntryFormDelegate<String> {
  RecordingDelegate();

  final List<CalendarScheduleCheck<String>> checks =
      <CalendarScheduleCheck<String>>[];

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return RecordingFields(session, checks);
  }
}

/// What the last tap on Open answered.
late Future<CalendarEntry<String>?> opened;

/// Lays the test out at 800 by 1400 and opens what [open] shows from an
/// app's Open button, letting it settle.
Future<void> pumpOpener(
  WidgetTester tester,
  Future<CalendarEntry<String>?> Function(BuildContext context) open,
) async {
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
                  opened = open(context);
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
}

/// The create form over [store] from [start] to [end] on a draft booked
/// on [resources], under [policy], at Wednesday's start, its fields made by
/// [delegate].
Future<CalendarEntry<String>?> Function(BuildContext context) createOver(
  CalendarStore<String> store,
  DateTime start,
  DateTime end, {
  required Set<CalendarResource> resources,
  CalendarEditPolicy<String>? policy,
  CalendarEntryFormDelegate<String> delegate = const NoteDelegate(),
}) {
  return (context) {
    return showCalendarEntryCreateForm<String>(
      context,
      store: store,
      range: CalendarCreateRange(start: start, end: end),
      payload: "",
      color: noteColor,
      delegate: delegate,
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      policy: policy,
      now: wednesdayStart,
      resources: resources,
    );
  };
}

/// The edit form of [id] over [store], of [delegate], under [policy], at
/// Wednesday's start, its pickers' times on steps of [minuteStep].
Future<CalendarEntry<String>?> Function(BuildContext context) editOf(
  CalendarStore<String> store,
  String id, {
  CalendarEntryFormDelegate<String> delegate = const NoteDelegate(),
  CalendarEditPolicy<String>? policy,
  int minuteStep = CalendarDates.defaultSlotMinutes,
}) {
  return (context) {
    return showCalendarEntryEditForm<String>(
      context,
      store: store,
      id: id,
      delegate: delegate,
      hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
      policy: policy,
      now: wednesdayStart,
      minuteStep: minuteStep,
    );
  };
}

/// The form's Save.
Finder saveFinder() {
  return find.descendant(
    of: formFinder(),
    matching: find.widgetWithText(FilledButton, "Save"),
  );
}

/// Writes [title] in the open form's title and taps Save, then settles.
Future<void> saveTitled(WidgetTester tester, String title) async {
  await tester.enterText(fieldFinder("Title"), title);
  await tester.tap(saveFinder());
  await tester.pumpAndSettle();
}

/// The text of the message under the Start row, or null for none.
String? startMessage(WidgetTester tester) {
  final found = find.byKey(scheduleStartErrorKey);
  return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
}

/// The loading state of the workspace over a store whose reads wait: none,
/// so that a frame settles while they do.
Widget noLoading(BuildContext context, CalendarLoadingState state) {
  return const SizedBox.shrink();
}

/// A [HeldReads] that stores each create it is sent, recording it in
/// [created].
class CreatingReads extends HeldReads {
  final List<CalendarEntry<String>> created = <CalendarEntry<String>>[];

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    created.add(draft);
    return Future<CalendarEntry<String>>.value(draft.copyWith(id: "made"));
  }
}

/// A data source reading through a [HeldAvailabilitySource], [held],
/// whose calls the test answers, that stores each create it is sent,
/// recording it in [created], so a Save the form lets through closes the
/// form and stores the entry.
final class CreatingAvailabilitySource
    implements CalendarDataSource<String>, CalendarAvailabilitySource {
  final HeldAvailabilitySource held = HeldAvailabilitySource();

  final List<CalendarEntry<String>> created = <CalendarEntry<String>>[];

  /// The `read` calls [held] holds.
  List<HeldCall<List<CalendarEntry<String>>>> get reads {
    return held.reads;
  }

  /// The `readAvailability` calls [held] holds.
  List<HeldCall<CalendarSourceAvailability>> get availabilityReads {
    return held.availabilityReads;
  }

  @override
  Future<List<CalendarEntry<String>>> read(DateTime first, DateTime last) {
    return held.read(first, last);
  }

  @override
  Future<CalendarSourceAvailability> readAvailability(
    DateTime first,
    DateTime last,
  ) {
    return held.readAvailability(first, last);
  }

  @override
  Future<CalendarEntry<String>> create(CalendarEntry<String> draft) {
    created.add(draft);
    return Future<CalendarEntry<String>>.value(draft.copyWith(id: "made"));
  }

  @override
  Future<CalendarEntry<String>> replace(CalendarEntry<String> entry) {
    return held.replace(entry);
  }

  @override
  Future<void> delete(String id) {
    return held.delete(id);
  }
}

/// Answers each read [source] holds that [answered] has not, with the
/// entries of [entries] that have a part in its days, and settles.
Future<void> answerReads(
  WidgetTester tester,
  HeldReads source,
  List<CalendarEntry<String>> entries,
  Set<int> answered,
) async {
  for (final (index, read) in source.held.indexed) {
    if (!answered.add(index)) {
      continue;
    }
    final first = CalendarDates.dayNumber(read.first);
    final last = CalendarDates.dayNumber(read.last);
    read.answer.complete(<CalendarEntry<String>>[
      for (final entry in entries)
        if (CalendarDates.dayNumber(entry.start) <= last &&
            CalendarDates.lastDayNumberOf(entry.start, entry.end) >= first)
          entry,
    ]);
  }
  await tester.pumpAndSettle();
}

/// Whether a read [source] holds covers [day].
bool readsDay(HeldReads source, DateTime day) {
  final number = CalendarDates.dayNumber(day);
  return source.held.any((read) {
    return CalendarDates.dayNumber(read.first) <= number &&
        CalendarDates.dayNumber(read.last) >= number;
  });
}

/// Wednesday, April 29 2026, a week after the workspace clock's, which the
/// KS store has not read.
final DateTime nextWednesday = DateTime(2026, 4, 29);

/// Sunday, April 26 2026, the last day the KS store shows.
final DateTime sunday = DateTime(2026, 4, 26);

/// Monday, April 27 2026, the day after the KS store's last.
final DateTime nextMonday = DateTime(2026, 4, 27);

/// The two overlap policies the KS tests run under, by the name each
/// test's id carries.
const Map<String, CalendarEditPolicy<String>> overlapPolicies =
    <String, CalendarEditPolicy<String>>{
      "no overlaps": NoOverlapsPolicy<String>(),
      "per-resource": perStylist,
    };

/// The KS store: a caching store over [source], with no read-ahead, showing
/// 2026-04-20 to 2026-04-26, that read answered with [entries].
Future<CachingCalendarStore<String>> ksStoreOf(
  WidgetTester tester,
  HeldReads source, [
  List<CalendarEntry<String>> entries = const <CalendarEntry<String>>[],
]) async {
  final store = CachingCalendarStore<String>(dataSource: source, readAhead: 0);
  addTearDown(store.dispose);
  store.show(DateTime(2026, 4, 20), sunday);
  source.held.single.answer.complete(entries);
  await tester.pump();
  return store;
}

/// Moves the open form's start day to [day], keeping its times, as the
/// schedule editor reports a pick of its start date, without a frame.
void moveScheduleTo(WidgetTester tester, DateTime day) {
  final editor = tester.widget<CalendarScheduleEditor<String>>(
    find.byType(CalendarScheduleEditor<String>),
  );
  editor.onChanged(editor.check.schedule.withStartDay(day));
}

/// The KS form: the create form over [store], the KS store, of a draft on
/// A from 10:00 to 11:00 on Wednesday under [policy], its schedule then
/// moved to [nextWednesday] and one frame pumped.
Future<void> pumpKsForm(
  WidgetTester tester,
  CalendarStore<String> store,
  CalendarEditPolicy<String> policy,
) async {
  await pumpOpener(
    tester,
    createOver(store, at(10), at(11), resources: onA, policy: policy),
  );
  moveScheduleTo(tester, nextWednesday);
  await tester.pump();
}

/// The text of the message under the End row, or null for none.
String? endMessage(WidgetTester tester) {
  final found = find.byKey(scheduleEndErrorKey);
  return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
}

/// The activity indicator Save shows while it is busy.
Finder saveBusy() {
  return find.descendant(
    of: formFinder(),
    matching: find.byType(CalendarActivityIndicator),
  );
}

/// The open form's Retry, after its unchecked message.
Finder retryFinder() {
  return formButton(const DefaultCalendarLocalizations().retry);
}

/// Pumps a frame, then a frame every 100 ms for two seconds: the frames
/// settle as `pumpAndSettle` settles them, but where Save's activity
/// indicator spins on, the test goes on to the assertion that it stopped.
Future<void> settleFrames(WidgetTester tester) async {
  await tester.pump();
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The index in [source]'s held reads of the last one covering [day] that
/// is not answered.
int heldReadOf(HeldReads source, DateTime day) {
  final number = CalendarDates.dayNumber(day);
  return source.held.lastIndexWhere((read) {
    return !read.answer.isCompleted &&
        CalendarDates.dayNumber(read.first) <= number &&
        CalendarDates.dayNumber(read.last) >= number;
  });
}

/// A store of no entries, holding [series], whose `isRead` answers false
/// for each day of [unread], and which records the scheduler's phase and
/// the days of each [prefetch], reading nothing.
final class RecordingStore extends MemoryCalendarStore<String> {
  RecordingStore(Iterable<DateTime> unread, {super.series})
    : _unread = <int>{for (final day in unread) CalendarDates.dayNumber(day)};

  final Set<int> _unread;

  final List<({SchedulerPhase phase, DateTime first, DateTime last})>
  prefetches = <({SchedulerPhase phase, DateTime first, DateTime last})>[];

  @override
  bool isRead(DateTime day) {
    return !_unread.contains(CalendarDates.dayNumber(day));
  }

  @override
  void prefetch(DateTime first, DateTime last) {
    prefetches.add((
      phase: SchedulerBinding.instance.schedulerPhase,
      first: first,
      last: last,
    ));
  }
}

/// A per-resource Save waiting: the KS form over [store] under the
/// per-resource policy, given a title, Save tapped and one frame pumped,
/// [source] holding a read covering [nextWednesday] and Save busy (setup
/// sanity).
Future<void> pumpWaitingSave(
  WidgetTester tester,
  CalendarStore<String> store,
  CreatingReads source,
) async {
  await pumpKsForm(tester, store, perStylist);
  expect(readsDay(source, nextWednesday), isTrue);
  await tester.enterText(fieldFinder("Title"), "Cut");
  await tester.tap(saveFinder());
  await tester.pump();
  expect(source.created, isEmpty);
  expect(saveBusy(), findsOneWidget);
}

/// A page holding the form of [entry], else of a draft on A from 10:00 to
/// 11:00 on [nextWednesday], under the per-resource policy, over the store
/// its state's [StorePageState.show] last gave it, else [store].
class StorePage extends StatefulWidget {
  const StorePage({super.key, required this.store, this.entry});

  final CalendarStore<String> store;

  final CalendarEntry<String>? entry;

  @override
  State<StorePage> createState() {
    return StorePageState();
  }
}

class StorePageState extends State<StorePage> {
  late CalendarStore<String> _store = widget.store;

  late final CalendarEntry<String> _entry =
      widget.entry ??
      CalendarEntry<String>(
        start: dayAt(nextWednesday, 10),
        end: dayAt(nextWednesday, 11),
        title: "",
        color: noteColor,
        payload: "",
        resources: onA,
      );

  /// Rebuilds the form over [store].
  void show(CalendarStore<String> store) {
    setState(() {
      _store = store;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CalendarEntryForm<String>(
        store: _store,
        entry: _entry,
        delegate: const NoteDelegate(),
        hourLabelFormat: CalendarHourLabelFormat.twentyFourHour,
        policy: perStylist,
        now: wednesdayStart,
      ),
    );
  }
}

/// A delegate of [ThrowingFields], whose validation throws once [armed]
/// is set.
final class ThrowingDelegate extends CalendarEntryFormDelegate<String> {
  bool armed = false;

  @override
  CalendarEntryFormFields<String> createFields(
    CalendarEntryFormSession<String> session,
  ) {
    return ThrowingFields(session, this);
  }
}

/// No fields, whose payload is the entry's and whose validation names no
/// problem until their delegate is armed, and then throws [broken].
final class ThrowingFields extends CalendarEntryFormFields<String> {
  ThrowingFields(super.session, this.delegate);

  static final StateError broken = StateError("the validation broke");

  final ThrowingDelegate delegate;

  @override
  String get payload {
    return session.entry.payload;
  }

  @override
  Map<Object, String> validate() {
    if (delegate.armed) {
      throw broken;
    }
    return const <Object, String>{};
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    return const <Widget>[];
  }
}

void main() {
  testWidgets("KS1 a create form on a draft booked on A refuses Save over "
      "A's entry and saves over B's, the stored entry booked on A", (
    tester,
  ) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("a1", "Trim", at(9), at(10), onA),
      booked("b1", "Perm", at(11), at(12), onB),
    ]);
    addTearDown(store.dispose);

    await pumpOpener(
      tester,
      createOver(store, at(9), at(10), resources: onA, policy: perStylist),
    );
    await saveTitled(tester, "Cut");
    expect(formFinder(), findsOneWidget);
    expect(store.entriesOn(wednesday), hasLength(2));

    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();
    await pumpOpener(
      tester,
      createOver(store, at(11), at(12), resources: onA, policy: perStylist),
    );
    await saveTitled(tester, "Cut");
    expect(formFinder(), findsNothing);
    final stored = await opened;
    expect(stored!.resources, onA);
    expect(store.storedEntry(stored.id!)!.resources, onA);
  });

  testWidgets("KS2 Save of a change a booking rule only warns of stores it, "
      "and the fields' scheduleMessagesOf receives a check carrying the "
      "warning", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("s1", "Shift", at(9), at(10), onA),
    ]);
    addTearDown(store.dispose);
    final delegate = RecordingDelegate();
    await pumpOpener(
      tester,
      editOf(store, "s1", delegate: delegate, policy: WarnsAtNine()),
    );
    await saveTitled(tester, "Long shift");
    expect(formFinder(), findsNothing);
    expect(store.storedEntry("s1")!.title, "Long shift");
    expect(delegate.checks.last.warnings.single, isA<Overtime>());
  });

  testWidgets("KS3 Save of a stored entry booked on A keeps A", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("s1", "Shift", at(9), at(10), onA),
    ]);
    addTearDown(store.dispose);
    await pumpOpener(tester, editOf(store, "s1"));
    await saveTitled(tester, "Late shift");
    expect(formFinder(), findsNothing);
    // Setup sanity: Save wrote the edit.
    expect(store.storedEntry("s1")!.title, "Late shift");
    expect(store.storedEntry("s1")!.resources, onA);
    expect((await opened)!.resources, onA);
  });

  testWidgets("KS4 with createResources {A}, createOnSelectedDay opens the "
      "create form on the first slot free of A's entries, which a B entry "
      "shares, its draft booked on A; the workspace hands the calendar its "
      "createResources as given, across a parent's build", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("b1", "Perm", dayAt(thursday, 8), dayAt(thursday, 10), onB),
      booked("a1", "Trim", dayAt(thursday, 8), dayAt(thursday, 8, 30), onA),
    ]);
    addTearDown(store.dispose);
    final controller = controllerOf(
      store,
      selectedDay: thursday,
      editPolicyOf: (settings) {
        return perStylist;
      },
    );
    final resources = <CalendarResource>{stylistA};
    await pumpWorkspace(tester, controller, createResources: resources);
    expect(identical(calendarOf(tester).createResources, resources), isTrue);
    await pumpWorkspace(tester, controller, createResources: resources);
    expect(identical(calendarOf(tester).createResources, resources), isTrue);

    controller.createOnSelectedDay();
    await tester.pumpAndSettle();
    final draft = openForm(tester).entry;
    expect(draft.start, dayAt(thursday, 8, 30));
    expect(draft.resources, onA);
  });

  testWidgets("KS5 in the workspace under a rule warning at 09:00, a grid "
      "move to 09:00 is written and onMoveWarnings receives its request; a "
      "move to 10:00 calls it not; and a held move to 09:00 calls it not "
      "where the workspace is unmounted, or given another controller, "
      "before the write completes", (tester) async {
    final warned = <CalendarMoveRequest<String>>[];
    void onMoveWarnings(CalendarMoveRequest<String> request) {
      warned.add(request);
    }

    CalendarEditPolicy<String> warnsAtNine(CalendarSettings settings) {
      return WarnsAtNine();
    }

    final store = storeOf(<CalendarEntry<String>>[
      note("m", "Meeting", dayAt(thursday, 8), dayAt(thursday, 9)),
    ]);
    addTearDown(store.dispose);
    final controller = controllerOf(store, editPolicyOf: warnsAtNine);
    await pumpWorkspace(tester, controller, onMoveWarnings: onMoveWarnings);
    await moveBlockDown(tester, blockOf("m"));
    expect(store.storedEntry("m")!.start, dayAt(thursday, 9));
    expect(warned, hasLength(1));
    expect(warned.single.requested.start, dayAt(thursday, 9));
    expect(warned.single.warnings.single, isA<Overtime>());

    await moveBlockDown(tester, blockOf("m"));
    // Setup sanity: the second move was written.
    expect(store.storedEntry("m")!.start, dayAt(thursday, 10));
    expect(warned, hasLength(1));

    for (final away in <String>["unmounted", "another controller"]) {
      final held = HeldStore(
        entries: <CalendarEntry<String>>[
          note("m", "Meeting", dayAt(thursday, 8), dayAt(thursday, 9)),
        ],
      );
      addTearDown(held.dispose);
      final heldController = controllerOf(held, editPolicyOf: warnsAtNine);
      await pumpWorkspace(
        tester,
        heldController,
        onMoveWarnings: onMoveWarnings,
      );
      await moveBlockDown(tester, blockOf("m"), settle: false);
      // Setup sanity: the move waits on the store, carrying the warning.
      expect(held.moves, hasLength(1), reason: away);
      if (away == "unmounted") {
        await pumpWorkspace(tester, heldController, shown: false);
      } else {
        final other = storeOf(<CalendarEntry<String>>[]);
        addTearDown(other.dispose);
        await pumpWorkspace(
          tester,
          controllerOf(other, editPolicyOf: warnsAtNine),
          onMoveWarnings: onMoveWarnings,
        );
      }
      held.moves.single.complete(
        note("m", "Meeting", dayAt(thursday, 9), dayAt(thursday, 10)),
      );
      await tester.pumpAndSettle();
      expect(warned, hasLength(1), reason: away);
    }
  });

  testWidgets("KS6 a form open on a change of an A entry under a weekly "
      "cap at 40 hours shows the cap's refusal once another write books A "
      "for an hour on another day of the week, with no schedule edit", (
    tester,
  ) async {
    final monday = DateTime(2026, 4, 20);
    final store = storeOf(<CalendarEntry<String>>[
      booked("mon", "Mon", dayAt(monday, 0), dayAt(monday, 13), onA),
      booked("tue", "Tue", dayAt(tuesday, 0), dayAt(tuesday, 13), onA),
      booked("thu", "Thu", dayAt(thursday, 0), dayAt(thursday, 13), onA),
      booked("s1", "Shift", at(9), at(10), onA),
    ]);
    addTearDown(store.dispose);
    final delegate = RecordingDelegate();
    await pumpOpener(
      tester,
      editOf(store, "s1", delegate: delegate, policy: WeeklyHoursCap()),
    );
    // Setup sanity: A's week holds 40 hours, the cap, which it admits.
    expect(startMessage(tester), isNull);
    expect(delegate.checks.last.problems, isEmpty);

    final friday = DateTime(2026, 4, 24);
    await store.create(
      CalendarEntry<String>(
        start: dayAt(friday, 0),
        end: dayAt(friday, 1),
        title: "Fri",
        color: noteColor,
        payload: "Fri",
        resources: onA,
      ),
    );
    await tester.pumpAndSettle();
    expect(delegate.checks.last.problems, <Matcher>[isA<WeeklyCapRefused>()]);
    expect(
      startMessage(tester),
      const DefaultCalendarKitLocalizations().scheduleOtherProblemMessage,
    );
  });

  testWidgets("KS7 under a buffer rule of 15 minutes the start picker of a "
      "form on an A entry does not offer the time that ends the entry 10 "
      "minutes before A's next booking, and offers one 15 minutes clear", (
    tester,
  ) async {
    final store = storeOf(<CalendarEntry<String>>[
      booked("s1", "Shift", at(9), at(10), onA),
      booked("n1", "Next", at(12, 10), at(13), onA),
    ]);
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      editOf(
        store,
        "s1",
        policy: CalendarBufferRule<String, Stylist>(
          buffer: const Duration(minutes: 15),
        ),
        minuteStep: 5,
      ),
    );
    await openTimePicker(tester, "Start time");
    expect(timeEnabled(tester, "Start time", "11:00"), isFalse);
    expect(timeEnabled(tester, "Start time", "10:55"), isTrue);
  });

  testWidgets("KS8 under a weekly cap and the per-resource policy, over a "
      "caching store whose week holds a day it has not read, "
      "createOnSelectedDay opens no form and says the unread-days message, "
      "though the hours' first step lies over an A entry; and no read of "
      "the unread day is sent", (tester) async {
    final nextSunday = DateTime(2026, 4, 26);
    final entries = <CalendarEntry<String>>[
      booked("a1", "Trim", dayAt(thursday, 8), dayAt(thursday, 8, 30), onA),
    ];
    final source = CreatingReads();
    final store = CachingCalendarStore<String>(dataSource: source);
    addTearDown(store.dispose);
    final settings = workspaceSettings.copyWith(
      weekdays: CalendarWeekdaySet.of(const <int>[
        0,
        1,
        2,
        3,
        4,
        5,
        6,
      ], firstColumn: 6),
    );
    final controller = controllerOf(
      store,
      settings: settings,
      selectedDay: thursday,
      editPolicyOf: (chosen) {
        return CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          perStylist,
          WeeklyHoursCap(),
        ]);
      },
    );
    await pumpWorkspace(
      tester,
      controller,
      createResources: onA,
      loadingBuilder: noLoading,
    );
    final answered = <int>{};
    await answerReads(tester, source, entries, answered);
    // Setup sanity: the store read the shown week, Sunday to Saturday, and
    // not the Sunday that ends Thursday's week from Monday.
    expect(readsDay(source, thursday), isTrue);
    expect(store.isRead(nextSunday), isFalse);

    controller.createOnSelectedDay();
    await tester.pumpAndSettle();
    await answerReads(tester, source, entries, answered);
    expect(formFinder(), findsNothing);
    expect(
      snackBarText(
        const DefaultCalendarKitLocalizations().scheduleUnreadDaysMessage,
      ),
      findsOneWidget,
    );
    expect(source.created, isEmpty);
    expect(readsDay(source, nextSunday), isFalse);
  });

  testWidgets("KS9 the workspace hands the calendar its slotSearch as given, "
      "across a parent's build, which the calendar controller's "
      "searchSlots asks; with none the calendar has none", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    final controller = controllerOf(store);
    final answer = <CalendarSlot>[
      CalendarSlot(
        start: dayAt(thursday, 14),
        end: dayAt(thursday, 15),
        resource: stylistA,
      ),
    ];
    final search = FixedSearch(answer);
    await pumpWorkspace(tester, controller, slotSearch: search);
    expect(identical(calendarOf(tester).slotSearch, search), isTrue);
    await pumpWorkspace(tester, controller, slotSearch: search);
    expect(identical(calendarOf(tester).slotSearch, search), isTrue);
    final slots = await controller.calendar.searchSlots(
      CalendarSlotQuery(
        length: const Duration(minutes: 60),
        resources: const <CalendarResource>[stylistA],
        from: thursday,
        days: 1,
      ),
    );
    expect(slots, answer);

    await pumpWorkspace(tester, controller);
    expect(calendarOf(tester).slotSearch, isNull);
  });

  test("KM1 the form names a booking rule's buffer refusal by the other "
      "entry's title, its capacity refusal by the capacity, and a range "
      "over unread days, each apart from the fallback and in the strings "
      "it is given", () {
    const strings = DefaultCalendarKitLocalizations();
    const words = BookingWords();
    final other = booked("n1", "Standup", at(9), at(10), onA);
    final buffer = CalendarScheduleBufferRefused<String>(other, stylistA);
    const capacity = CalendarScheduleCapacityRefused(stylistA, 3);
    final unread = CalendarScheduleUnreadDays(wednesday, wednesday);
    final fallback = CalendarEntryForm.scheduleProblemMessage(const _Unnamed());
    // Setup sanity: the fallback is the other-problem message.
    expect(fallback, strings.scheduleOtherProblemMessage);

    for (final problem in <CalendarScheduleProblem>[buffer, capacity, unread]) {
      expect(
        CalendarEntryForm.scheduleProblemMessage(problem),
        isNot(fallback),
        reason: "$problem",
      );
    }
    expect(
      CalendarEntryForm.scheduleProblemMessage(buffer),
      contains("Standup"),
    );
    expect(CalendarEntryForm.scheduleProblemMessage(capacity), contains("3"));

    expect(
      CalendarEntryForm.scheduleProblemMessage(buffer, strings: words),
      "Keep clear of Standup.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(capacity, strings: words),
      "Full at 3.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(unread, strings: words),
      "Not loaded.",
    );
  });

  testWidgets("KS10 Save of a stored entry keeps what the store took of it "
      "while the form was open and the form did not change: its resources "
      "and its colour, beside the title the form changed", (tester) async {
    const recoloured = Color(0xFF884422);
    final store = storeOf(<CalendarEntry<String>>[
      booked("s1", "Shift", at(9), at(10), onA),
    ]);
    addTearDown(store.dispose);
    await pumpOpener(tester, editOf(store, "s1"));
    // Another writer books the entry on B and recolours it.
    await store.update(
      store.storedEntry("s1")!.copyWith(resources: onB, color: recoloured),
    );
    await tester.pump();
    await saveTitled(tester, "Late shift");
    final stored = store.storedEntry("s1")!;
    expect(stored.title, "Late shift");
    expect(stored.resources, onB);
    expect(stored.color, recoloured);
  });

  testWidgets("KV1 the create form names an availability rule's refusal "
      "under Start and refuses Save: a resource unavailable, and the "
      "calendar closed", (tester) async {
    final store = storeOf(<CalendarEntry<String>>[]);
    addTearDown(store.dispose);
    const strings = DefaultCalendarKitLocalizations();

    await pumpOpener(
      tester,
      createOver(
        store,
        at(18),
        at(19),
        resources: onA,
        policy: CalendarAvailabilityRule<String>(
          resources: <CalendarResource, CalendarAvailability>{
            stylistA: workweek,
          },
        ),
      ),
    );
    expect(startMessage(tester), strings.scheduleUnavailableMessage);
    await saveTitled(tester, "Cut");
    expect(formFinder(), findsOneWidget);
    expect(store.entriesOn(wednesday), isEmpty);

    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();
    await pumpOpener(
      tester,
      createOver(
        store,
        at(18),
        at(19),
        resources: const <CalendarResource>{},
        policy: CalendarAvailabilityRule<String>(calendar: workweek),
      ),
    );
    expect(startMessage(tester), strings.scheduleClosedMessage);
    await saveTitled(tester, "Cut");
    expect(formFinder(), findsOneWidget);
    expect(store.entriesOn(wednesday), isEmpty);
  });

  test("KV2 the form names each availability and booking window refusal "
      "by its own message, the notice's by its minutes and the horizon's by "
      "its days, apart from the fallback and in the strings it is given", () {
    const strings = DefaultCalendarKitLocalizations();
    const words = AvailabilityWords();
    const unavailable = CalendarScheduleUnavailable(stylistA, atEnd: false);
    const closed = CalendarScheduleClosed(atEnd: true);
    const soon = CalendarScheduleTooSoon(stylistA, Duration(hours: 2));
    const far = CalendarScheduleTooFar(stylistA, 30);
    final fallback = CalendarEntryForm.scheduleProblemMessage(const _Unnamed());
    // Setup sanity: the fallback is the other-problem message.
    expect(fallback, strings.scheduleOtherProblemMessage);

    final messages = <CalendarScheduleProblem, String>{
      unavailable: strings.scheduleUnavailableMessage,
      closed: strings.scheduleClosedMessage,
      soon: strings.scheduleTooSoonMessage(120),
      far: strings.scheduleTooFarMessage(30),
    };
    for (final MapEntry(key: problem, value: message) in messages.entries) {
      expect(
        CalendarEntryForm.scheduleProblemMessage(problem),
        isNot(fallback),
        reason: "$problem",
      );
      expect(
        CalendarEntryForm.scheduleProblemMessage(problem),
        message,
        reason: "$problem",
      );
    }
    expect(
      CalendarEntryForm.scheduleProblemMessage(unavailable, strings: words),
      "Busy then.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(closed, strings: words),
      "Closed then.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(soon, strings: words),
      "Wait 120 minutes.",
    );
    expect(
      CalendarEntryForm.scheduleProblemMessage(far, strings: words),
      "Within 30 days.",
    );
  });

  testWidgets("KV3 over a store whose availability read failed, the create "
      "form names no problem under Start, and its Save sends nothing and "
      "says the availability could not be checked, with a Retry, reading "
      "nothing; once a retry reads A's hours, it names A unavailable", (
    tester,
  ) async {
    final source = CreatingAvailabilitySource();
    final store = CachingCalendarStore<String>(
      dataSource: source,
      readAhead: 0,
    );
    addTearDown(store.dispose);
    const strings = DefaultCalendarKitLocalizations();
    final policy = CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      perStylist,
      CalendarAvailabilityRule<String>(fromReader: true),
    ]);
    store.show(DateTime(2026, 4, 20), DateTime(2026, 4, 26));
    source.reads.single.answer(<CalendarEntry<String>>[]);
    source.availabilityReads.single.fail(StateError("e"));
    await tester.pump();
    // Setup sanity: Wednesday's read failed.
    expect(store.isRead(wednesday), isFalse);
    expect(store.readFailed(wednesday), isTrue);
    final reads = source.reads.length;
    final availabilityReads = source.availabilityReads.length;

    await pumpOpener(
      tester,
      createOver(store, at(18), at(19), resources: onA, policy: policy),
    );
    expect(startMessage(tester), isNull);
    await saveTitled(tester, "Cut");
    expect(formFinder(), findsOneWidget);
    expect(find.text(strings.scheduleUncheckedMessage), findsOneWidget);
    expect(retryFinder(), findsOneWidget);
    expect(source.created, isEmpty);
    expect(source.reads, hasLength(reads));
    expect(source.availabilityReads, hasLength(availabilityReads));

    await tester.tap(formButton("Cancel"));
    await tester.pumpAndSettle();
    store.retry();
    source.reads.last.answer(<CalendarEntry<String>>[]);
    source.availabilityReads.last.answer(
      CalendarSourceAvailability(
        resources: <CalendarResource, CalendarAvailability>{
          stylistA: salonHoursOfA(),
        },
      ),
    );
    await tester.pump();
    expect(store.isRead(wednesday), isTrue);
    expect(store.readFailed(wednesday), isFalse);
    await pumpOpener(
      tester,
      createOver(store, at(18), at(19), resources: onA, policy: policy),
    );
    expect(startMessage(tester), strings.scheduleUnavailableMessage);
    await saveTitled(tester, "Cut");
    expect(formFinder(), findsOneWidget);
    expect(source.created, isEmpty);
    expect(store.entriesOn(wednesday), isEmpty);
  });

  testWidgets("KV4 over a store holding A's hours whose read of Wednesday "
      "again failed, the create form names no problem under Start, and its "
      "Save sends nothing and says the availability could not be checked, "
      "with a Retry, reading nothing", (tester) async {
    final source = CreatingAvailabilitySource();
    final store = CachingCalendarStore<String>(
      dataSource: source,
      readAhead: 0,
    );
    addTearDown(store.dispose);
    const strings = DefaultCalendarKitLocalizations();
    final policy = CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
      perStylist,
      CalendarAvailabilityRule<String>(fromReader: true),
    ]);
    store.show(DateTime(2026, 4, 20), DateTime(2026, 4, 26));
    source.reads.single.answer(<CalendarEntry<String>>[]);
    source.availabilityReads.single.answer(
      CalendarSourceAvailability(
        resources: <CalendarResource, CalendarAvailability>{
          stylistA: salonHoursOfA(),
        },
      ),
    );
    await tester.pump();
    store.invalidate(wednesday, wednesday);
    source.reads.last.answer(<CalendarEntry<String>>[]);
    source.availabilityReads.last.fail(StateError("e"));
    await tester.pump();
    // Setup sanity: Wednesday was read, and its read again failed.
    expect(store.isRead(wednesday), isTrue);
    expect(store.readFailed(wednesday), isTrue);
    final reads = source.reads.length;
    final availabilityReads = source.availabilityReads.length;

    await pumpOpener(
      tester,
      createOver(store, at(10), at(11), resources: onA, policy: policy),
    );
    expect(startMessage(tester), isNull);
    await saveTitled(tester, "Cut");
    expect(formFinder(), findsOneWidget);
    expect(find.text(strings.scheduleUncheckedMessage), findsOneWidget);
    expect(retryFinder(), findsOneWidget);
    expect(source.created, isEmpty);
    expect(store.entriesOn(wednesday), isEmpty);
    expect(source.reads, hasLength(reads));
    expect(source.availabilityReads, hasLength(availabilityReads));
  });

  for (final MapEntry(key: name, value: policy) in overlapPolicies.entries) {
    testWidgets("KS11 $name: a form moved to a day the store has not read "
        "reads it and names no problem, and a Save waits busy for the read, "
        "then creates", (tester) async {
      const strings = DefaultCalendarKitLocalizations();
      final source = CreatingReads();
      final store = await ksStoreOf(tester, source);
      await pumpKsForm(tester, store, policy);
      // Setup sanity: the store has not read the day the form moved to.
      expect(store.isRead(nextWednesday), isFalse);
      expect(readsDay(source, nextWednesday), isTrue);
      expect(
        source.held.skip(1).where((read) {
          return read.answer.isCompleted;
        }),
        isEmpty,
      );
      expect(startMessage(tester), isNull);
      expect(endMessage(tester), isNull);
      expect(find.text(strings.scheduleUnreadDaysMessage), findsNothing);
      expect(find.text(strings.scheduleUncheckedMessage), findsNothing);

      await tester.enterText(fieldFinder("Title"), "Cut");
      await tester.tap(saveFinder());
      await tester.pump();
      expect(source.created, isEmpty);
      expect(saveBusy(), findsOneWidget);
      expect(isEnabled(tester, formButton("Cancel")), isFalse);

      await answerReads(tester, source, <CalendarEntry<String>>[], <int>{0});
      expect(source.created, hasLength(1));
      expect(source.created.single.start, dayAt(nextWednesday, 10));
      expect(source.created.single.end, dayAt(nextWednesday, 11));
      expect(formFinder(), findsNothing);
    }, skip: name == "no overlaps");

    testWidgets("KS12 $name: a Save waiting on the read of its day shows the "
        "overlap the read brings, sends nothing, and takes input again", (
      tester,
    ) async {
      final trim = booked(
        "t1",
        "Trim",
        dayAt(nextWednesday, 10),
        dayAt(nextWednesday, 11),
        onA,
      );
      final source = CreatingReads();
      final store = await ksStoreOf(tester, source);
      await pumpKsForm(tester, store, policy);
      expect(readsDay(source, nextWednesday), isTrue);
      await tester.enterText(fieldFinder("Title"), "Cut");
      await tester.tap(saveFinder());
      await tester.pump();
      // Setup sanity: the Save waits.
      expect(saveBusy(), findsOneWidget);

      source.held[heldReadOf(source, nextWednesday)].answer.complete(
        <CalendarEntry<String>>[trim],
      );
      await settleFrames(tester);
      expect(source.created, isEmpty);
      expect(formFinder(), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(CalendarScheduleOverlapNotice<String>),
          matching: find.text("Trim"),
        ),
        findsWidgets,
      );
      final editor = tester.widget<CalendarScheduleEditor<String>>(
        find.byType(CalendarScheduleEditor<String>),
      );
      expect(
        editor.check.problems,
        contains(CalendarScheduleOverlapRefused<String>(trim)),
      );
      expect(saveBusy(), findsNothing);
      expect(isEnabled(tester, formButton("Cancel")), isTrue);
    }, skip: name == "no overlaps");

    testWidgets("KS13 $name: a Save whose day's read fails sends nothing and "
        "says the availability could not be checked, with a Retry that "
        "reads the day again", (tester) async {
      const strings = DefaultCalendarKitLocalizations();
      final source = CreatingReads();
      final store = await ksStoreOf(tester, source);
      await pumpKsForm(tester, store, policy);
      final read = heldReadOf(source, nextWednesday);
      expect(read, isNot(-1));
      await tester.enterText(fieldFinder("Title"), "Cut");
      await tester.tap(saveFinder());
      await tester.pump();
      // Setup sanity: the Save waits.
      expect(saveBusy(), findsOneWidget);

      source.held[read].answer.completeError(StateError("e"));
      await settleFrames(tester);
      // Setup sanity: the read of the day failed.
      expect(store.readFailed(nextWednesday), isTrue);
      expect(source.created, isEmpty);
      expect(startMessage(tester), isNull);
      expect(find.text(strings.scheduleUncheckedMessage), findsOneWidget);
      expect(retryFinder(), findsOneWidget);
      expect(isEnabled(tester, formButton("Cancel")), isTrue);

      final reads = source.held.length;
      await tester.tap(saveFinder());
      await tester.pumpAndSettle();
      expect(source.created, isEmpty);
      expect(source.held, hasLength(reads));

      await tester.tap(retryFinder());
      await tester.pump();
      expect(source.held.length, greaterThan(reads));
      expect(heldReadOf(source, nextWednesday), greaterThanOrEqualTo(reads));
      expect(find.text(strings.scheduleUncheckedMessage), findsNothing);
    }, skip: name == "no overlaps");

    testWidgets("KS16 $name: a form whose schedule runs into a day the store "
        "has not read reads it, names no unread days, and shows the refused "
        "overlap of the day it has read", (tester) async {
      const strings = DefaultCalendarKitLocalizations();
      final source = CreatingReads();
      final store = await ksStoreOf(tester, source, <CalendarEntry<String>>[
        booked("t1", "Trim", dayAt(sunday, 22), dayAt(sunday, 23), onA),
      ]);
      await pumpOpener(
        tester,
        createOver(
          store,
          dayAt(sunday, 22, 30),
          dayAt(nextMonday, 0, 30),
          resources: onA,
          policy: policy,
        ),
      );
      await tester.pump();
      // Setup sanity: the store has not read Monday.
      expect(store.isRead(nextMonday), isFalse);
      expect(readsDay(source, nextMonday), isTrue);
      expect(find.text(strings.overlapHeading(1, 1)), findsOneWidget);
      expect(find.text(strings.scheduleUnreadDaysMessage), findsNothing);
    }, skip: name == "no overlaps");
  }

  testWidgets("KS14 under the per-resource policy and a buffer of an hour, "
      "a form whose buffer reaches a day the store has not read reads it "
      "and names no problem, and a Save waits for the read, then "
      "creates", (tester) async {
    final source = CreatingReads();
    final store = await ksStoreOf(tester, source);
    await pumpOpener(
      tester,
      createOver(
        store,
        dayAt(sunday, 22, 30),
        dayAt(sunday, 23, 30),
        resources: onA,
        policy: CalendarEditPolicy<String>.all(<CalendarEditPolicy<String>>[
          perStylist,
          CalendarBufferRule<String, Stylist>(buffer: const Duration(hours: 1)),
        ]),
      ),
    );
    // Setup sanity: the store read Sunday and not Monday.
    expect(store.isRead(sunday), isTrue);
    expect(store.isRead(nextMonday), isFalse);
    expect(readsDay(source, nextMonday), isTrue);
    expect(startMessage(tester), isNull);

    await tester.enterText(fieldFinder("Title"), "Cut");
    await tester.tap(saveFinder());
    await tester.pump();
    expect(source.created, isEmpty);
    await answerReads(tester, source, <CalendarEntry<String>>[], <int>{0});
    expect(source.created, hasLength(1));
  });

  testWidgets("KS15 the form reads the day its check names unread once, "
      "after the frame", (tester) async {
    final store = RecordingStore(<DateTime>[nextWednesday]);
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createOver(
        store,
        dayAt(nextWednesday, 10),
        dayAt(nextWednesday, 11),
        resources: onA,
        policy: perStylist,
      ),
    );
    expect(store.prefetches, hasLength(1));
    final prefetch = store.prefetches.single;
    expect(prefetch.phase, SchedulerPhase.postFrameCallbacks);
    expect(prefetch.first, nextWednesday);
    expect(prefetch.last, nextWednesday);
  });

  testWidgets("KS17 a per-resource Save waiting on the read of its day "
      "ends its wait at a new store and creates there", (tester) async {
    final source = CreatingReads();
    final store = await ksStoreOf(tester, source);
    final page = GlobalKey<StorePageState>();
    await pumpOpener(tester, (context) {
      return Navigator.of(context).push<CalendarEntry<String>>(
        MaterialPageRoute<CalendarEntry<String>>(
          builder: (context) {
            return StorePage(key: page, store: store);
          },
        ),
      );
    });
    expect(readsDay(source, nextWednesday), isTrue);
    await tester.enterText(fieldFinder("Title"), "Cut");
    await tester.tap(saveFinder());
    await tester.pump();
    // Setup sanity: the Save waits.
    expect(source.created, isEmpty);
    expect(saveBusy(), findsOneWidget);

    final memory = MemoryCalendarStore<String>();
    addTearDown(memory.dispose);
    page.currentState!.show(memory);
    await settleFrames(tester);
    final made = memory.entriesOn(nextWednesday).map((shown) {
      return shown.entry;
    });
    expect(made, hasLength(1));
    expect(made.single.start, dayAt(nextWednesday, 10));
    expect(made.single.end, dayAt(nextWednesday, 11));
    expect(made.single.resources, onA);
    expect(source.created, isEmpty);
    expect(formFinder(), findsNothing);
  });

  testWidgets("KS18 a per-resource Save waiting on the read of its day "
      "ends its wait at a zone change, reads the day on the new clock, and "
      "creates once it is read", (tester) async {
    ensureZones();
    final tokyo = tz.getLocation("Asia/Tokyo");
    final source = CreatingReads();
    final store = await ksStoreOf(tester, source);
    await pumpWaitingSave(tester, store, source);
    final before = source.held.length;

    store.zone = tokyo;
    await tester.pump();
    expect(source.created, isEmpty);
    final number = CalendarDates.dayNumber(nextWednesday);
    expect(
      source.held.skip(before).any((read) {
        return CalendarDates.dayNumber(read.first) <= number &&
            CalendarDates.dayNumber(read.last) >= number;
      }),
      isTrue,
    );

    await answerReads(tester, source, <CalendarEntry<String>>[], <int>{0});
    expect(source.created, hasLength(1));
    expect(
      source.created.single.start.isAtSameMomentAs(
        tz.TZDateTime(tokyo, 2026, 4, 29, 10),
      ),
      isTrue,
    );
    expect(formFinder(), findsNothing);
  });

  testWidgets("KS19 a per-resource Save waiting on the read of its day "
      "ends as the form is disposed, sending nothing, and a form disposed "
      "before the frame of its check reads nothing", (tester) async {
    final source = CreatingReads();
    final store = await ksStoreOf(tester, source);
    await pumpWaitingSave(tester, store, source);
    final held = source.held.length;
    await tester.pumpWidget(const SizedBox());
    source.held[heldReadOf(source, nextWednesday)].answer.complete(
      <CalendarEntry<String>>[],
    );
    await tester.pump();
    expect(source.created, isEmpty);
    expect(source.held, hasLength(held));
    expect(tester.takeException(), isNull);

    final recording = RecordingStore(<DateTime>[nextWednesday]);
    addTearDown(recording.dispose);
    await pumpOpener(
      tester,
      createOver(recording, at(10), at(11), resources: onA, policy: perStylist),
    );
    // Setup sanity: Wednesday is read, so the form read nothing.
    expect(recording.prefetches, isEmpty);
    moveScheduleTo(tester, nextWednesday);
    await tester.pumpWidget(const SizedBox());
    expect(recording.prefetches, isEmpty);
  });

  testWidgets("KS20 two checks in one frame read once after it, the days "
      "the form then shows", (tester) async {
    final mayWednesday = DateTime(2026, 5, 6);
    final store = RecordingStore(<DateTime>[nextWednesday, mayWednesday]);
    addTearDown(store.dispose);
    await pumpOpener(
      tester,
      createOver(store, at(10), at(11), resources: onA, policy: perStylist),
    );
    // Setup sanity: Wednesday is read, so the form read nothing.
    expect(store.prefetches, isEmpty);
    moveScheduleTo(tester, nextWednesday);
    moveScheduleTo(tester, mayWednesday);
    await tester.pump();
    expect(store.prefetches, hasLength(1));
    final prefetch = store.prefetches.single;
    expect(prefetch.phase, SchedulerPhase.postFrameCallbacks);
    expect(prefetch.first, mayWednesday);
    expect(prefetch.last, mayWednesday);
  });

  testWidgets("KS21 an occurrence's Save waiting on the read of its day "
      "ends its wait at a new store, and asks its scope of and writes to "
      "that store", (tester) async {
    final thursdayAfter = DateTime(2026, 4, 30);
    final cut = CalendarSeries<String>(
      id: "cut",
      start: dayAt(wednesday, 10),
      end: dayAt(wednesday, 11),
      rule: CalendarWeeklyRecurrence(
        weekdays: CalendarWeekdaySet.of(const <int>[2]),
      ),
      title: "Cut",
      color: noteColor,
      payload: "Cut",
      resources: onA,
    );
    final first = RecordingStore(
      <DateTime>[thursdayAfter],
      series: <CalendarSeries<String>>[cut],
    );
    addTearDown(first.dispose);
    final second = MemoryCalendarStore<String>(
      series: <CalendarSeries<String>>[cut],
    );
    addTearDown(second.dispose);
    final page = GlobalKey<StorePageState>();
    final occurrence = first.storedEntry("cut@2026-04-22")!;
    await pumpOpener(tester, (context) {
      return Navigator.of(context).push<CalendarEntry<String>>(
        MaterialPageRoute<CalendarEntry<String>>(
          builder: (context) {
            return StorePage(key: page, store: first, entry: occurrence);
          },
        ),
      );
    });
    moveScheduleTo(tester, thursdayAfter);
    await tester.pump();
    await tester.tap(saveFinder());
    await tester.pump();
    // Setup sanity: the Save waits on the day the first store has not read.
    expect(saveBusy(), findsOneWidget);
    expect(dialogButton("This item"), findsNothing);

    page.currentState!.show(second);
    await tester.pumpAndSettle();
    expect(dialogButton("This item"), findsOneWidget);
    await tester.tap(dialogButton("This item"));
    await tester.pumpAndSettle();
    expect(formFinder(), findsNothing);
    expect(first.storedEntry("cut@2026-04-22")!.start, dayAt(wednesday, 10));
    expect(
      second.storedEntry("cut@2026-04-22")!.start,
      dayAt(thursdayAfter, 10),
    );
  });

  testWidgets("KS22 a Save that waits drops the unchecked message and its "
      "Retry an earlier Save left", (tester) async {
    const strings = DefaultCalendarKitLocalizations();
    final mayWednesday = DateTime(2026, 5, 6);
    final source = CreatingReads();
    final store = await ksStoreOf(tester, source);
    await pumpKsForm(tester, store, perStylist);
    source.held[heldReadOf(source, nextWednesday)].answer.completeError(
      StateError("e"),
    );
    await settleFrames(tester);
    await tester.enterText(fieldFinder("Title"), "Cut");
    await tester.tap(saveFinder());
    await settleFrames(tester);
    moveScheduleTo(tester, mayWednesday);
    await tester.pump();
    // Setup sanity: the first Save left the message and its Retry, and the
    // form reads the day it moved to.
    expect(find.text(strings.scheduleUncheckedMessage), findsOneWidget);
    expect(retryFinder(), findsOneWidget);
    expect(heldReadOf(source, mayWednesday), isNot(-1));

    await tester.tap(saveFinder());
    await tester.pump();
    // Setup sanity: the Save waits.
    expect(saveBusy(), findsOneWidget);
    expect(retryFinder(), findsNothing);
    expect(find.text(strings.scheduleUncheckedMessage), findsNothing);
  });

  testWidgets("KS23 a Save whose fields throw on the check after its wait "
      "takes input again, that error going on", (tester) async {
    final source = CreatingReads();
    final store = await ksStoreOf(tester, source);
    final delegate = ThrowingDelegate();
    await pumpOpener(
      tester,
      createOver(
        store,
        at(10),
        at(11),
        resources: onA,
        policy: perStylist,
        delegate: delegate,
      ),
    );
    moveScheduleTo(tester, nextWednesday);
    await tester.pump();
    await tester.enterText(fieldFinder("Title"), "Cut");
    final uncaught = <Object>[];
    // The Save goes on in the zone it was tapped in.
    await runZonedGuarded(
      () async {
        await tester.tap(saveFinder());
      },
      (error, stackTrace) {
        uncaught.add(error);
      },
    );
    await tester.pump();
    // Setup sanity: the Save waits.
    expect(saveBusy(), findsOneWidget);

    delegate.armed = true;
    source.held[heldReadOf(source, nextWednesday)].answer.complete(
      <CalendarEntry<String>>[],
    );
    await settleFrames(tester);
    expect(uncaught, <Matcher>[same(ThrowingFields.broken)]);
    expect(saveBusy(), findsNothing);
    expect(isEnabled(tester, formButton("Cancel")), isTrue);
  });
}
