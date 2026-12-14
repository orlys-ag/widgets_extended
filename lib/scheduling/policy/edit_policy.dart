/// The edit policy: the limits on what may change of a calendar's entries
/// and where new ones may start, and the time it answers at.
library;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_resource.dart';
import 'booking.dart';
import 'schedule_problem.dart';

/// The time a [CalendarEditPolicy] answers at: the clock reading [time],
/// and [today], the day the calendar marks as today, which a host may pin
/// to another day than [time]'s.
///
/// Compared and hashed by [time] and [today]. [timeOnToday] is computed
/// once, when the value is made.
@immutable
final class CalendarNow {
  /// The time [time], a UTC time taken as its local time, the same
  /// instant, with [today] taken to its local midnight. A [time] that is a
  /// `TZDateTime` keeps its zone, and [today]'s date is then that zone's
  /// day start, whichever clock [today] carries.
  factory CalendarNow({required DateTime time, required DateTime today}) {
    // A plain UTC time names no clock: it is converted, not refused.
    final zone = time is TZDateTime ? time.location : null;
    final local = zone == null ? time.toLocal() : time;
    final DateTime day;
    if (zone == null) {
      day = DateTime(today.year, today.month, today.day);
    } else {
      day = CalendarDates.dateOfDayNumber(
        CalendarDates.dayNumber(today),
        zone: zone,
      );
    }
    final into = Duration(
      seconds: local.second,
      milliseconds: local.millisecond,
      microseconds: local.microsecond,
    );
    final dayNumber = CalendarDates.dayNumber(day);
    final wall =
        dayNumber * CalendarDates.minutesPerDay +
        CalendarDates.minuteOfDay(local);
    DateTime onToday;
    if (sameTime(CalendarDates.dateOnly(local), day)) {
      onToday = local.subtract(into);
    } else if (zone == null) {
      onToday = DateTime(
        day.year,
        day.month,
        day.day,
        local.hour,
        local.minute,
      );
    } else {
      onToday = _firstReadingFrom(wall, zone);
    }
    if (onToday.hour != local.hour || onToday.minute != local.minute) {
      // The constructor rolls a time today's clock skips past the skip by
      // the clock's change, and a zone's clock reads a later minute there.
      // The first minute after the skip is the time of day's first reading,
      // rounded up or not.
      onToday = _firstReadingFrom(wall, zone);
    } else if (into > Duration.zero) {
      onToday = onToday.add(const Duration(minutes: 1));
    }
    return CalendarNow._(
      local,
      day,
      onToday,
      CalendarDates.dayNumber(onToday) > dayNumber,
    );
  }

  const CalendarNow._(
    this.time,
    this.today,
    this.timeOnToday,
    this._timeOnTodayOnLaterDay,
  );

  /// The instant of the first wall minute from [wall]
  /// ([CalendarDates.wallMinuteOf]) that [zone]'s clock, or with none the
  /// device's, reads ([CalendarDates.timeAtWallMinute]): [wall]'s own, or
  /// past a stretch the clock skips, the first minute after it. Ends at the
  /// first minute after a stretch the clock skips, which it reads.
  static DateTime _firstReadingFrom(int wall, Location? zone) {
    var minute = wall;
    var reading = CalendarDates.timeAtWallMinute(minute, zone: zone);
    while (reading == null) {
      minute++;
      reading = CalendarDates.timeAtWallMinute(minute, zone: zone);
    }
    return reading;
  }

  /// The clock reading, a local time, one given in UTC kept as its local
  /// time, the same instant; a `TZDateTime` given keeps its zone.
  final DateTime time;

  /// The day the calendar marks as today, read from the given today's year,
  /// month and day, so a UTC today names the same date: its local midnight,
  /// or the day start of [time]'s zone where [time] carries one.
  final DateTime today;

  /// [time]'s time of day on [today], rounded up to a whole minute, since
  /// a minute any part of which has passed is past: the next day's start
  /// for a time past 23:59, and where [today]'s clock skips that time of
  /// day, the first minute after the skip. Where [today] is [time]'s date
  /// it is [time] itself, rounded, so on a day whose clock repeats a
  /// stretch it keeps [time]'s occurrence.
  final DateTime timeOnToday;

  /// Whether [timeOnToday] lies on a later day than [today], computed with
  /// it, so a reader compares no `DateTime` field (`timeOnTodayOnLaterDay`).
  final bool _timeOnTodayOnLaterDay;

  @override
  bool operator ==(Object other) {
    return other is CalendarNow &&
        sameTime(other.time, time) &&
        sameTime(other.today, today);
  }

  @override
  int get hashCode {
    return Object.hash(time, today);
  }

  @override
  String toString() {
    return "CalendarNow($time, today ${CalendarDates.isoDate(today)})";
  }
}

/// Whether [now]'s [CalendarNow.timeOnToday] lies on a later day than its
/// [CalendarNow.today], as the next day's start for a time past 23:59 does.
/// Reads a field the value computed when it was made.
bool timeOnTodayOnLaterDay(CalendarNow now) {
  return now._timeOnTodayOnLaterDay;
}

/// Which edges of an entry may be dragged to resize it: its start's, its
/// end's, both or neither.
enum CalendarResizeEdges {
  /// Neither edge.
  none,

  /// The start's edge alone.
  start,

  /// The end's edge alone.
  end,

  /// Both edges.
  both;

  /// Whether the start's edge may be dragged.
  bool get hasStart {
    return this == CalendarResizeEdges.start ||
        this == CalendarResizeEdges.both;
  }

  /// Whether the end's edge may be dragged.
  bool get hasEnd {
    return this == CalendarResizeEdges.end || this == CalendarResizeEdges.both;
  }
}

/// The candidates [CalendarOverlapCandidate]'s constructor has built, in a
/// debug build; tests read differences.
int debugOverlapCandidateCount = 0;

/// Adds one to [debugOverlapCandidateCount] in a debug build.
void noteOverlapCandidate() {
  assert(() {
    debugOverlapCandidateCount++;
    return true;
  }());
}

/// A change [CalendarEditPolicy.mayOverlap] is asked about: the times it
/// gives, [start] to [end], the [entry] it changes, none for a create, and
/// the [resources] it books.
///
/// Compared and hashed by [start], [end], [entry] and [resources]. Its
/// constructor is not const because it counts each candidate built, in a
/// debug build (`noteOverlapCandidate`).
@immutable
final class CalendarOverlapCandidate<T> {
  /// The change of [entry], or with none a create, to the times [start] to
  /// [end], booking [resources], or where that is null the entry's
  /// resources. It checks neither time, and holds [resources] as given.
  CalendarOverlapCandidate({
    required this.start,
    required this.end,
    this.entry,
    Set<CalendarResource>? resources,
  }) : _resources = resources {
    noteOverlapCandidate();
  }

  /// The start of the times the change gives; for a create drag in Week
  /// and Day, of the range a release would report.
  final DateTime start;

  /// The end of the times the change gives; for a create drag in Week and
  /// Day, of the range a release would report.
  final DateTime end;

  /// The entry a move or a resize changes, as stored, with its payload;
  /// null for a create.
  final CalendarEntry<T>? entry;

  final Set<CalendarResource>? _resources;

  /// The resources the change books: those it was given, or with none its
  /// [entry]'s ([CalendarEntry.resources]), or with no entry none.
  Set<CalendarResource> get resources {
    return _resources ?? entry?.resources ?? const <CalendarResource>{};
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarOverlapCandidate<T> &&
        sameTime(other.start, start) &&
        sameTime(other.end, end) &&
        other.entry == entry &&
        setEquals(other.resources, resources);
  }

  @override
  int get hashCode {
    final resources = this.resources;
    if (resources.isEmpty) {
      return Object.hash(start, end, entry);
    }
    return Object.hash(start, end, entry, Object.hashAllUnordered(resources));
  }

  @override
  String toString() {
    final resources = this.resources;
    return "CalendarOverlapCandidate("
        "${CalendarDates.isoDate(start)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(start))} "
        "to ${CalendarDates.isoDate(end)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(end))}, "
        "${entry ?? "a create"}"
        "${resources.isEmpty ? "" : ", booked on $resources"})";
  }
}

/// The changes [CalendarChange]'s constructor has built, in a debug build;
/// tests read differences.
int debugCalendarChangeCount = 0;

/// Adds one to [debugCalendarChangeCount] in a debug build.
void noteCalendarChange() {
  assert(() {
    debugCalendarChangeCount++;
    return true;
  }());
}

/// A change of a stored entry: the [entry] as stored, and the [start],
/// [end] and kind ([isAllDay]) the change requests, which a move or a
/// resize of it gives, or a form's edit of its schedule.
/// [CalendarEditPolicy.refusalsOf] is asked about it.
///
/// What a change requests grows as a field: a later field is a getter
/// backed by an optional named constructor parameter whose absence takes
/// the stored [entry]'s value, so a later release tells a policy more of a
/// change without a new parameter of [CalendarEditPolicy.refusalsOf].
///
/// Compared and hashed by [entry], [start], [end] and [isAllDay]. Its
/// constructor is not const because it counts each change built, in a
/// debug build (`noteCalendarChange`).
@immutable
final class CalendarChange<T> {
  /// The change of [entry] to the times [start] to [end], all-day where
  /// [isAllDay] and timed otherwise. It checks neither time.
  CalendarChange({
    required this.entry,
    required this.start,
    required this.end,
    required this.isAllDay,
  }) {
    noteCalendarChange();
  }

  /// The entry the change is of, as stored, with its payload.
  final CalendarEntry<T> entry;

  /// The start the change requests.
  final DateTime start;

  /// The end the change requests.
  final DateTime end;

  /// Whether the change requests an all-day entry; a timed one otherwise.
  /// A move between the all-day strip and the slots changes the kind,
  /// possibly with the times unchanged.
  final bool isAllDay;

  @override
  bool operator ==(Object other) {
    return other is CalendarChange<T> &&
        other.entry == entry &&
        sameTime(other.start, start) &&
        sameTime(other.end, end) &&
        other.isAllDay == isAllDay;
  }

  @override
  int get hashCode {
    return Object.hash(entry, start, end, isAllDay);
  }

  @override
  String toString() {
    return "CalendarChange($entry, "
        "${CalendarDates.isoDate(start)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(start))} "
        "to ${CalendarDates.isoDate(end)} "
        "${CalendarDates.isoTime(CalendarDates.minuteOfDay(end))}, "
        "${isAllDay ? "all-day" : "timed"})";
  }
}

/// The limits on what may change of a calendar's entries, and where a new
/// entry may start: each answer asked of an entry, a change or a day, at
/// the time [CalendarNow] gives.
///
/// A host extends it, in a class it declares `final` or `base`, and
/// overrides what it limits: every member answers permissively here, so a
/// subclass overriding nothing limits nothing. The answers are questions:
/// they must not mutate, and answer from what they are given and the
/// policy's own final fields alone. An answer that throws is the host's
/// error. A subclass with fields compares them in `==` and `hashCode`.
///
/// The views ask it only where they are editable, and read [dayLimit],
/// [allowsOverlaps], [refusesOverlapsByResource] and [bookingRules], and
/// Week and Day [refusesEveryOverlap] where [allowsOverlaps] is false, each
/// time they take a policy. They ask
/// [mayOverlap] only where [allowsOverlaps] is false, and a per-pair ask
/// through [mayOverlap]'s default, or through [CalendarEditPolicy.all], reads
/// [allowsOverlaps] again. An answer that throws in a drag's gates, which the
/// views ask during a drag and inside their pointer handlers, is reported
/// through [FlutterError.reportError] and refuses; one that throws in a build,
/// a press or a tap goes through; one that throws where a new minute or a store
/// notify asks again what a view shows is reported through
/// [FlutterError.reportError], the view showing what the last answer gave; and
/// one that throws while a create drag in Week or Day tests its range, at a
/// change of the slot under its pointer, a store notify or a new minute, is
/// reported through [FlutterError.reportError] and ends the drag. A booking
/// rule's answer ([bookingRules]) that throws is reported through
/// [FlutterError.reportError] and refuses in a drag's gates and crossings, in
/// the drop gate the board asks at each block's build for its semantics move
/// actions, which then advertise that move no more, and at a move's or a
/// resize's report, which then requests nothing; it goes through at a
/// create's report, of Week's and Day's create drags and step presses,
/// Agenda's add buttons, Month's long press and `CalendarController.createOn`,
/// and in Agenda's build of its add buttons, as a press's, a tap's and a
/// build's do; and it is reported and ends the drag in a create drag's range
/// test. A view given a policy not `==` to the last cancels a move, a resize
/// or a create range in flight, so a host's policy defines value equality, or
/// is kept as one instance across builds.
@immutable
abstract base class CalendarEditPolicy<T> {
  /// Const, so a subclass can be const.
  const CalendarEditPolicy();

  /// A policy that allows only what each of [policies] allows: [refusalsOf]
  /// answers the refusals of the first of them that refuses, and none where
  /// none does, and each other answer is the strictest of theirs:
  /// [mayMove], [mayEdit], [mayDelete], [admitsChange] and [allowsOverlaps]
  /// are true where every one's is;
  /// [mayOverlap] is true where every one's is, a policy whose
  /// [allowsOverlaps] is true allowing every pair and not being asked;
  /// [refusesEveryOverlap] is true where that of any one whose
  /// [allowsOverlaps] is false is; [refusesOverlapsByResource] is true
  /// where its [allowsOverlaps] is false and that of every one whose
  /// [allowsOverlaps] is false is; [bookingRules] are every one's rules,
  /// in their order; [resizableEdges] are the edges every
  /// one gives; [earliestStartOn] is the latest instant they give, and
  /// null where any gives null; and [dayLimit] is the least limit they
  /// give, and null where none gives one. A plain day given to
  /// [earliestStartOn] under a `now` whose time carries a zone is read as
  /// that date's day start in the zone, so with no policies it answers that
  /// day start. With no policies it limits nothing. Over two
  /// `HistoryLockPolicy`s with the weaker first, such as
  /// `CalendarEditPolicy.all([HistoryLockPolicy(),
  /// HistoryLockPolicy(lockEarlierToday: true)])`, [refusalsOf] answers
  /// the weaker lock's problems for a change both refuse, which may differ
  /// from those the stricter answers alone: for an entry in progress at
  /// today's start that has ended by the current minute, a move gets
  /// [CalendarScheduleStartKept] where the stricter answers
  /// [CalendarScheduleLocked]. It refuses exactly the changes the stricter
  /// refuses alone.
  ///
  /// It asks [policies] in their order and stops once an answer settles
  /// its own: at a refusal, at a policy that refuses every overlap, at no
  /// edge left that every policy asked gives, or at a null earliest start;
  /// so a later policy is not asked. An
  /// answer that throws throws out of it. It holds a copy of [policies], and
  /// compares equal to another of the same type argument and of equal
  /// policies in the same order.
  factory CalendarEditPolicy.all(Iterable<CalendarEditPolicy<T>> policies) {
    return _AllEditPolicies<T>(
      List<CalendarEditPolicy<T>>.unmodifiable(policies),
    );
  }

  /// Whether [entry] may move as a whole, to other times or days. True
  /// here.
  bool mayMove(CalendarEntry<T> entry, CalendarNow now) {
    return true;
  }

  /// Which of [entry]'s edges may be dragged to resize it. Both here.
  CalendarResizeEdges resizableEdges(CalendarEntry<T> entry, CalendarNow now) {
    return CalendarResizeEdges.both;
  }

  /// Whether [entry] may be edited outside a move or a resize, as a form
  /// edits its title or times. True here.
  bool mayEdit(CalendarEntry<T> entry, CalendarNow now) {
    return true;
  }

  /// Whether [entry] may be deleted. True here.
  bool mayDelete(CalendarEntry<T> entry, CalendarNow now) {
    return true;
  }

  /// Whether [refusalsOf] answers no problem for [change] at [now]: a
  /// question for a host's code.
  ///
  /// A policy limits changes through [refusalsOf] and does not override
  /// this. The module never asks it, asking [refusalsOf] itself, so an
  /// override, which the analyzer reports as
  /// `invalid_override_of_non_virtual_member`, is asked by no view, rule or
  /// check. An implementation of [refusalsOf] never asks it of its own
  /// policy, since it answers through [refusalsOf].
  @nonVirtual
  bool admitsChange(CalendarChange<T> change, CalendarNow now) {
    return refusalsOf(change, now).isEmpty;
  }

  /// The reasons [change], a change of a stored entry, is refused at
  /// [now], in the order the policy gives them; empty where it is
  /// admitted. Empty here.
  ///
  /// A refusal names one problem or more, of the module's
  /// [CalendarScheduleProblem] subclasses or of the host's own, and a
  /// refusal that names no reason of its own answers
  /// `const <CalendarScheduleProblem>[CalendarScheduleRefused()]`. It is
  /// asked of a stored entry's change only, never of a create, whose start
  /// [earliestStartOn] limits. Its askers read the answer and never modify
  /// or keep it, so a const list answer allocates nothing per ask.
  ///
  /// Its askers: `CalendarEditRules.admitsTimes`, through which a
  /// calendar's Week and Day ask it at each placement a move or a resize
  /// tests, per pointer move, and, as they build an entry's piece for
  /// editing, for each move its accessibility actions offer, per layout;
  /// and the schedule check, `CalendarScheduleCheck`, which reports the
  /// answer. An implementation never asks its own policy's [admitsChange],
  /// which answers through this member, so such an ask recurses without
  /// end.
  List<CalendarScheduleProblem> refusalsOf(
    CalendarChange<T> change,
    CalendarNow now,
  ) {
    return const <CalendarScheduleProblem>[];
  }

  /// The earliest instant a new entry may start at on [day], a day's start:
  /// [day] itself for no limit; an instant on it, which carries the
  /// occurrence of a time [day]'s clock repeats; and null, or an instant on
  /// a later day, where none may start on it. [day] here.
  ///
  /// The answer may be given on any clock, a plain UTC time or a
  /// `TZDateTime` of another zone than [day]'s included: the edit rules
  /// read it as its instant on [day]'s clock (`CalendarEarliestStart`).
  DateTime? earliestStartOn(DateTime day, CalendarNow now) {
    return day;
  }

  /// The most days, counting each day it has any part of, that a range a
  /// gesture gives may cover; null for no limit, and otherwise at least 1.
  /// A [DayLimitPolicy] combined with other policies
  /// ([CalendarEditPolicy.all]) gives them one. Null here.
  int? get dayLimit {
    return null;
  }

  /// Whether two entries may share time, which the views read for Week's
  /// and Day's moves, resizes and creates. Where it is true they go over
  /// other entries' times as over free ones; where it is false no move or
  /// resize gives a timed entry times another timed entry shares unless
  /// [mayOverlap] lets the two share them. A move dropped where the
  /// policy refuses lands at the nearest time
  /// whose sharing entries [mayOverlap] all allows, or where
  /// [refusesEveryOverlap] is true at the nearest time no other entry's
  /// block covers, or goes back; and a resize it refuses stops its dragged
  /// edge at the first entry in its way that [mayOverlap] refuses. An
  /// all-day entry shares time with none, so neither answer limits a bar
  /// within the all-day strip. A [NoOverlapsPolicy] combined with other
  /// policies ([CalendarEditPolicy.all]) makes it false for them. True
  /// here.
  ///
  /// It is the fast path of [mayOverlap]: where it is true nothing asks
  /// [mayOverlap], and where it is false the askers [mayOverlap] names ask
  /// it about each entry sharing the times of a change, or under
  /// [refusesOverlapsByResource] about each such entry booked on the
  /// change's resources, as each asker's entry there says.
  bool get allowsOverlaps {
    return true;
  }

  /// Whether [mayOverlap] refuses every pair it is asked about, where
  /// [allowsOverlaps] is false: true states that no change may share time
  /// with any timed entry. False here, which is correct for every policy,
  /// so a policy that overrides [mayOverlap] and not this getter is asked
  /// about each pair. A [NoOverlapsPolicy] answers true, and
  /// [CalendarEditPolicy.all] answers true where one of its policies whose
  /// [allowsOverlaps] is false does.
  ///
  /// Week and Day read it each time they take a policy whose
  /// [allowsOverlaps] is false, never per pair. Where it is false, a move
  /// dropped where the policy refuses tries the nearest times first,
  /// whether entries share them or not, and a resize it refuses tries each
  /// stop of its dragged edge in turn, asking about each; where it is true
  /// they pass by every time another entry's block covers, asking nothing
  /// about it. So a policy whose [mayOverlap] refuses every pair, such as
  /// one that overrides only [allowsOverlaps], to false, answers true to
  /// spare those asks. A policy that answers true while [mayOverlap]
  /// allows some pair lands its refused moves and resizes farther than
  /// [mayOverlap] requires, and never on times it refuses.
  bool get refusesEveryOverlap {
    return false;
  }

  /// Whether [mayOverlap] allows every pair whose candidate's resources
  /// ([CalendarOverlapCandidate.resources]) and the other entry's
  /// ([CalendarEntry.resources]) share none, where [allowsOverlaps] is
  /// false: true promises it, so an asker may read only the entries booked
  /// on the change's resources (`CalendarBookingReader.visitBooked`), treat
  /// every other entry as absent to every overlap question, and treat a
  /// change booked on no resource as sharing time with none. False here,
  /// which is correct for every policy; a [NoResourceOverlapsPolicy]
  /// answers true, and [CalendarEditPolicy.all] answers true where its
  /// [allowsOverlaps] is false and every one of its policies whose
  /// [allowsOverlaps] is false does.
  ///
  /// Read once when `CalendarEditRules` are made, never per pair. A policy
  /// that answers true while [mayOverlap] refuses a pair sharing no
  /// resource lets the askers pass that pair unasked.
  bool get refusesOverlapsByResource {
    return false;
  }

  /// The booking rules the askers ask of each timed change and create,
  /// beside the policy's other answers: none here. A [CalendarBookingRule]
  /// answers itself, [NoOverlapsPolicy] and [NoResourceOverlapsPolicy] one
  /// [CalendarOverlapRule] over themselves, and [CalendarEditPolicy.all]
  /// every one of its policies' rules in their order. Read once when
  /// `CalendarEditRules` are made, never per change.
  ///
  /// The edit rules join them: they drop every [CalendarOverlapRule] among
  /// them and, where [allowsOverlaps] is false, ask one over this policy
  /// first (`CalendarEditRules.overlapRule`), made of the overlap answers
  /// they read, which asks this policy's [mayOverlap]; so a policy that
  /// answers the overlap questions itself surfaces no rule for them. A
  /// calendar's views, which test overlaps themselves, ask the others
  /// (`CalendarEditRules.otherBookingRules`).
  List<CalendarBookingRule<T>> get bookingRules {
    return const <Never>[];
  }

  /// Whether the change [candidate] gives may share time with [other]:
  /// true lets the two share it. Here it answers [allowsOverlaps], so a
  /// policy that overrides only [allowsOverlaps], to false, refuses every
  /// pair it is asked about.
  ///
  /// It is asked only where [allowsOverlaps] is false, and only about a
  /// timed [other] that shares time with the candidate's times
  /// ([NoOverlapsPolicy.rangeSharesTime] of [CalendarOverlapCandidate.start]
  /// and [CalendarOverlapCandidate.end]) and that is not the entry the
  /// candidate changes ([CalendarOverlapCandidate.entry]). Its askers:
  ///
  /// - The edit rules' [CalendarOverlapRule], one over the policy, which
  ///   `CalendarEditRules.admitsBooking`,
  ///   `CalendarEditRules.bookingAnswerOf` and the conflict report
  ///   (`CalendarStoreConflictReport`) ask first among their booking
  ///   rules, asks about each timed entry its range reads that shares the
  ///   candidate's time: under [refusesOverlapsByResource] those booked on
  ///   the candidate's resources, and otherwise every entry, whatever its
  ///   resources.
  /// - `CalendarEditRules.firstSlot`, which Agenda's add buttons and
  ///   Month's long press take, takes the first slot no entry it is given
  ///   shares, and where none is, asks about each entry sharing a slot's
  ///   time, with a candidate of the slot's times, the create's resources
  ///   and no entry, and takes the first slot that shares time with none it
  ///   refuses. Under [refusesOverlapsByResource] the entries it tests are
  ///   only those booked on the create's resources, read through the
  ///   booking reader it is given or else from the entries it is given.
  /// - Week's and Day's moves and resizes, a bar dropped on the slots and
  ///   an end handle dragged into a later day ask, at each placement they
  ///   test, about each entry sharing the times the change would give,
  ///   with a candidate of those times and the stored entry, booking its
  ///   resources, and land on no placement that shares time with one it
  ///   refuses.
  /// - Their slot presses ask with a candidate of the slot's times, the
  ///   calendar's create resources and no entry, and start no create on a
  ///   slot sharing time with one it refuses.
  /// - Their create drags ask, at each change of the slot under the
  ///   pointer, at a store notify and at a new minute, about each entry
  ///   sharing the time of the range a release there would report, with a
  ///   candidate of that range, the calendar's create resources and no
  ///   entry; a refusal holds the range short of the refused entry nearest
  ///   the slot it started on, or to that slot alone where the entry shares
  ///   its time, and the held range is asked about again.
  /// - Under [refusesOverlapsByResource], Week's and Day's asks are only
  ///   about entries booked on the change's resources that the store shows
  ///   on the days the change covers, with each move the view has
  ///   requested and not yet seen written in place of its stored entry.
  ///
  /// One test of a change can ask about one pair more than once, so the
  /// answer is a question, as every answer of the policy is.
  bool mayOverlap(
    CalendarOverlapCandidate<T> candidate,
    CalendarEntry<T> other,
  ) {
    return allowsOverlaps;
  }
}

/// A policy that limits nothing: the one a `CalendarView` given no
/// `editPolicy` takes.
///
/// Two compare equal where their runtime types are the same.
final class UnrestrictedEditPolicy<T> extends CalendarEditPolicy<T> {
  /// Limits nothing.
  const UnrestrictedEditPolicy();

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType;
  }

  @override
  int get hashCode {
    return runtimeType.hashCode;
  }

  @override
  String toString() {
    return "UnrestrictedEditPolicy()";
  }
}

/// A policy that limits only the days a range a gesture gives may cover,
/// to [dayLimit], and allows everything else: combined with other policies
/// ([CalendarEditPolicy.all]), it gives them that limit.
///
/// Two compare equal where their runtime types and [dayLimit] are the
/// same.
final class DayLimitPolicy<T> extends CalendarEditPolicy<T> {
  /// Limits a range to [dayLimit] days.
  ///
  /// Throws an [ArgumentError], in every build, naming `dayLimit` for a
  /// [dayLimit] under 1.
  DayLimitPolicy(this.dayLimit) {
    if (dayLimit < 1) {
      throw ArgumentError.value(
        dayLimit,
        "dayLimit",
        "A day limit is at least 1",
      );
    }
  }

  @override
  final int dayLimit;

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is DayLimitPolicy<T> &&
        other.dayLimit == dayLimit;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, dayLimit);
  }

  @override
  String toString() {
    return "DayLimitPolicy($dayLimit)";
  }
}

/// A policy that forbids only overlaps, answering false to
/// [allowsOverlaps] and true to [refusesEveryOverlap], and allows
/// everything else: combined with other
/// policies ([CalendarEditPolicy.all]), it forbids overlaps under them.
/// Its [bookingRules] surface one [CalendarOverlapRule] over it.
///
/// Two compare equal where their runtime types are the same.
final class NoOverlapsPolicy<T> extends CalendarEditPolicy<T> {
  /// Forbids overlaps.
  const NoOverlapsPolicy();

  /// Whether the half-open ranges `[aStart, aEnd)` and `[bStart, bEnd)` of
  /// instants meet.
  static bool timesOverlap(
    DateTime aStart,
    DateTime aEnd,
    DateTime bStart,
    DateTime bEnd,
  ) {
    return aStart.isBefore(bEnd) && bStart.isBefore(aEnd);
  }

  /// Whether the timed range from [start] to [end] shares time with [other]:
  /// never for an all-day [other] ([CalendarEntry.isAllDay]), which shares
  /// time with nothing, and otherwise where their instants meet
  /// ([timesOverlap]). The range is read as timed whatever its times, from a
  /// day start to a day start too, so a caller passes only a timed range: an
  /// all-day one shares time with nothing ([entriesShareTime]).
  static bool rangeSharesTime(
    DateTime start,
    DateTime end,
    CalendarEntry<Object?> other,
  ) {
    if (other.isAllDay) {
      return false;
    }
    return timesOverlap(start, end, other.start, other.end);
  }

  /// Whether [a] and [b] share time, as this policy reads it: never where
  /// either is all-day, and otherwise where their instants meet. A data
  /// source that refuses the writes this policy refuses tests each write's
  /// entry against the stored ones with it.
  static bool entriesShareTime(
    CalendarEntry<Object?> a,
    CalendarEntry<Object?> b,
  ) {
    if (a.isAllDay) {
      return false;
    }
    return rangeSharesTime(a.start, a.end, b);
  }

  @override
  bool get allowsOverlaps {
    return false;
  }

  /// True: [mayOverlap], which this policy does not override, answers
  /// [allowsOverlaps], false, for every pair.
  @override
  bool get refusesEveryOverlap {
    return true;
  }

  /// One [CalendarOverlapRule] over this policy, a new list at each read.
  @override
  List<CalendarBookingRule<T>> get bookingRules {
    return <CalendarBookingRule<T>>[CalendarOverlapRule<T>(this)];
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType;
  }

  @override
  int get hashCode {
    return runtimeType.hashCode;
  }

  @override
  String toString() {
    return "NoOverlapsPolicy()";
  }
}

/// A policy that forbids two timed entries to share time only where they
/// share a resource of the kind [R], and allows everything else: an entry
/// booked on no resource of [R] shares time with any other, so one booked
/// on none conflicts with nothing. Combined with other policies
/// ([CalendarEditPolicy.all]), it keeps the bookings of each resource of
/// [R] apart under them.
///
/// [R] is the kind of resource whose bookings may not share time, such as
/// `NoResourceOverlapsPolicy<T, Stylist>()`; where a host names no type
/// arguments, as `const NoResourceOverlapsPolicy()` given as a
/// `CalendarEditPolicy<T>`, [R] is inferred as [CalendarResource], every
/// kind. It answers false to [allowsOverlaps] and [refusesEveryOverlap],
/// and true to [refusesOverlapsByResource], so the askers read only the
/// entries booked on a change's resources. Its [bookingRules] surface one
/// [CalendarOverlapRule] over it.
///
/// Two compare equal where their runtime types, which hold [R], are the
/// same.
final class NoResourceOverlapsPolicy<T, R extends CalendarResource>
    extends CalendarEditPolicy<T> {
  /// Forbids two bookings of a resource of [R] to share time.
  const NoResourceOverlapsPolicy();

  @override
  bool get allowsOverlaps {
    return false;
  }

  @override
  bool get refusesEveryOverlap {
    return false;
  }

  @override
  bool get refusesOverlapsByResource {
    return true;
  }

  /// False where a resource of [R] is among both [candidate]'s resources
  /// and [other]'s, testing the smaller set's members against the larger;
  /// true otherwise, so it allows a pair one side of which is booked on no
  /// resource. The askers ask it about such a pair where it is combined
  /// ([CalendarEditPolicy.all]) with a policy that forbids overlaps and
  /// answers [refusesOverlapsByResource] false, as they then ask about
  /// every entry sharing the time.
  @override
  bool mayOverlap(
    CalendarOverlapCandidate<T> candidate,
    CalendarEntry<T> other,
  ) {
    final mine = candidate.resources;
    final theirs = other.resources;
    final mineSmaller = mine.length <= theirs.length;
    final smaller = mineSmaller ? mine : theirs;
    final larger = mineSmaller ? theirs : mine;
    for (final resource in smaller) {
      if (resource is R && larger.contains(resource)) {
        return false;
      }
    }
    return true;
  }

  /// One [CalendarOverlapRule] over this policy, a new list at each read.
  @override
  List<CalendarBookingRule<T>> get bookingRules {
    return <CalendarBookingRule<T>>[CalendarOverlapRule<T>(this)];
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType;
  }

  @override
  int get hashCode {
    return runtimeType.hashCode;
  }

  @override
  String toString() {
    return "NoResourceOverlapsPolicy<$R>()";
  }
}

/// What a booking rule is asked about: the change's [candidate], its times,
/// its stored entry for a move or a resize and the resources it books, and
/// the time [now] it is asked at. One is made per test of a change and
/// shared by every rule asked; a later release tells a rule more as a field
/// of it.
///
/// Compared by both fields.
@immutable
final class CalendarBookingAsk<T> {
  /// The ask about [candidate] at [now].
  const CalendarBookingAsk({required this.candidate, required this.now});

  /// The change asked about.
  final CalendarOverlapCandidate<T> candidate;

  /// The time it is asked at.
  final CalendarNow now;

  @override
  bool operator ==(Object other) {
    return other is CalendarBookingAsk<T> &&
        other.candidate == candidate &&
        other.now == now;
  }

  @override
  int get hashCode {
    return Object.hash(candidate, now);
  }

  @override
  String toString() {
    return "CalendarBookingAsk($candidate, $now)";
  }
}

/// What a booking rule's start limits are asked of
/// ([CalendarBookingRule.startLimitsOf]): the slots of [day] booking
/// [resources] that change [entry], or create one where it is null, at
/// [now], read through [reader] less the entry [excludedId]; or, with no
/// [day], the bounds on every day alone. A later release tells a rule more
/// as a field of it.
///
/// Compared by [day] as an instant and by its clock, a `TZDateTime`'s zone
/// or the device's for a local time, which a rule may read, null equal
/// only to null; [resources] as a set, [now], [entry], [excludedId] and
/// [refused] by `==`, and [reader] by identity.
@immutable
final class CalendarStartAsk<T> {
  /// The ask about the slots of [day] booking [resources] at [now], read
  /// through [reader]; each held as given.
  ///
  /// Throws an [ArgumentError], in every build, naming `day` for a plain
  /// UTC time, a UTC time that is no `TZDateTime`, which names no clock.
  CalendarStartAsk({
    required this.day,
    required this.resources,
    required this.now,
    required this.reader,
    this.entry,
    this.excludedId,
    this.refused,
  }) {
    final day = this.day;
    if (day != null) {
      refusePlainUtc(day, "day");
    }
  }

  /// The civil day whose slots are asked about, a day start on the
  /// reader's clock; or null for an ask of the bounds on every day alone,
  /// [CalendarStartLimits.notBefore] and [CalendarStartLimits.notAfter].
  final DateTime? day;

  /// What each slot books, held as given.
  final Set<CalendarResource> resources;

  /// The time the rules are asked at.
  final CalendarNow now;

  /// The reader the asker reads through.
  final CalendarBookingReader<T> reader;

  /// The stored entry each slot changes; null for a create.
  final CalendarEntry<T>? entry;

  /// The stored entry every read leaves out.
  final String? excludedId;

  /// The candidate of a slot whose ask this rule's
  /// [CalendarBookingRule.answerOf] refused, where the asker asks after that
  /// refusal; null in every other ask.
  final CalendarOverlapCandidate<T>? refused;

  /// The entries booked over [range] as the booking path hands
  /// [CalendarBookingRule.answerOf] them: on those of [resources] the range
  /// names, all of them where it names none, or every entry for a range over
  /// every entry ([CalendarBookingRange.everyEntry]), the entry [excludedId]
  /// names left out. It tests no day.
  CalendarBookedEntries<T> bookedOver(CalendarBookingRange range) {
    return CalendarBookedEntries<T>(
      reader,
      range,
      resources: bookedResourcesOf(resources, range.resources),
      excludedId: excludedId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! CalendarStartAsk<T>) {
      return false;
    }
    final day = this.day;
    final otherDay = other.day;
    // The constructor refuses a plain UTC day, so [zoneOf] throws for
    // neither.
    return (day == null
            ? otherDay == null
            : otherDay != null &&
                  day.isAtSameMomentAs(otherDay) &&
                  zoneOf(day) == zoneOf(otherDay)) &&
        setEquals(other.resources, resources) &&
        other.now == now &&
        identical(other.reader, reader) &&
        other.entry == entry &&
        other.excludedId == excludedId &&
        other.refused == refused;
  }

  @override
  int get hashCode {
    final day = this.day;
    return Object.hash(
      day?.microsecondsSinceEpoch,
      day == null ? null : zoneOf(day),
      Object.hashAllUnordered(resources),
      now,
      identityHashCode(reader),
      entry,
      excludedId,
      refused,
    );
  }

  @override
  String toString() {
    final day = this.day;
    return "CalendarStartAsk("
        "${day == null ? "no day" : CalendarDates.isoDate(day)}, $resources, "
        "$now, ${entry ?? "a create"}"
        "${refused == null ? "" : ", refused $refused"})";
  }
}

/// A policy that limits bookings through one range hook: around each timed
/// change or create it names a range ([rangeOf]), and answers from the
/// entries booked on the change's resources over it ([answerOf]), with
/// refusals that refuse the change and warnings that let it go ahead.
///
/// A host extends it, in a class it declares `final` or `base`, and passes
/// it as a policy, alone or combined with others
/// ([CalendarEditPolicy.all]), whose [bookingRules] the askers read: the
/// edit rules (`CalendarEditRules.admitsBooking`,
/// `CalendarEditRules.bookingAnswerOf` and `CalendarEditRules.firstSlot`
/// where it is told the time), the schedule check, a calendar's views at
/// each gate, crossing and create of a timed change, and the conflict
/// report (`CalendarStoreConflictReport`) of each entry as it stands. The
/// edit rules, the schedule check and the report ask a
/// [CalendarOverlapRule] over their policy first; `firstSlot` and the
/// views, which answer the overlap questions apart, ask every other rule
/// (`CalendarEditRules.otherBookingRules`). It is asked only of a timed
/// change or create, never of an all-day one, which shares time with
/// nothing.
///
/// A null [rangeOf] means the rule does not apply: it reads nothing and is
/// asked no [answerOf]. A range holding a day the reader has not read
/// (`CalendarBookingReader.isRead`) refuses the change with a
/// [CalendarScheduleUnreadDays] without asking [answerOf], but where the
/// schedule check asks the [CalendarOverlapRule], which then also lists
/// its refusals over the entries the reader holds; a rule that
/// reads the reader's availability, as a `CalendarAvailabilityRule` whose
/// `fromReader` is true does, answers that refusal itself for a read day
/// whose availability the reader does not know. So a host whose
/// rules reach past the days the calendar shows gives its
/// `CachingCalendarStore` a `readAhead` that covers them. A read-ahead
/// reads only around the range the store shows, so it cannot cover the
/// days a calendar's views or a form reach beyond that range, such as
/// Agenda's rows past the month the store shows or a day a form's day
/// picker browses to: a host whose rules reach past those reads their days
/// itself (`CalendarEntryReader.prefetch`). The entries
/// [answerOf] visits are those booked on the candidate's resources that
/// the range names, or on all of them where it names none, and never
/// another resource's; or, for a range over every entry
/// ([CalendarBookingRange.everyEntry]), every entry over it, whatever its
/// resources, one booked on none included, through
/// `CalendarBookingReader.visitEntries`, which a host's own reader
/// overrides to show any; each with the changed entry left out. Both
/// answers are
/// questions, as every answer of the policy is, and keep neither the ask
/// nor the booked entries past the call.
abstract base class CalendarBookingRule<T> extends CalendarEditPolicy<T> {
  /// Const, so a subclass can be const.
  const CalendarBookingRule();

  /// This rule alone.
  @override
  @nonVirtual
  List<CalendarBookingRule<T>> get bookingRules {
    return <CalendarBookingRule<T>>[this];
  }

  /// The range this rule reads around [ask]'s change, on the change's
  /// clock; null where the rule does not apply to it.
  CalendarBookingRange? rangeOf(CalendarBookingAsk<T> ask);

  /// This rule's answer of [ask]'s change, from the entries [booked] over
  /// the range [rangeOf] named: [CalendarBookingAnswer.admitted] where it
  /// neither refuses nor warns.
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  );

  /// The limits ([CalendarStartLimits]) this rule answers for the slots
  /// [ask] names, each slot they name being one an asker passes over
  /// without asking [answerOf]; null, the default, names none.
  ///
  /// Every answer names only slots [answerOf] refuses: one asked with no
  /// [CalendarStartAsk.refused] the slots [CalendarStartLimits] states, and
  /// one asked with it given only the slots meeting its
  /// [CalendarStartLimits.closed] at which this rule's range ([rangeOf])
  /// holds the asked day. [CalendarStartLimits.notBefore] and
  /// [CalendarStartLimits.notAfter] bound the asked day's starts; an ask of
  /// no day ([CalendarStartAsk.day] null) asks, alone, bounds that hold on
  /// every day whatever the rule's entries.
  ///
  /// `CalendarEditRules.firstSlot`, `CalendarEditRules.createSlotOn` and the
  /// slot search ask it, where they are told the time and the rules are not
  /// empty, of each rule once before a walk's first slot, with no
  /// [CalendarStartAsk.refused], and once more, with it given, at the first
  /// refusal this rule's [answerOf] answers in the walk whose range holds
  /// the walk's day; a range over a day the reader has not read is refused
  /// before [answerOf] is asked, so it is no such refusal. The walk passes
  /// over, asking nothing, every slot the first answer names, and over a
  /// slot meeting the second's [CalendarStartLimits.closed], where this
  /// rule's range holds the walk's day, it asks [rangeOf] and tests the
  /// range's days but not [answerOf]. A store's series check asks it with
  /// no day, through a reader holding nothing, and reads
  /// [CalendarStartLimits.notAfter] alone, by its day: past its horizon
  /// days (`CalendarSeriesRules.horizonDays`) it asks the first occurrence
  /// starting after the last instant before [CalendarStartLimits.notAfter]'s
  /// clock first reads the day after the one it reads at it.
  CalendarStartLimits? startLimitsOf(CalendarStartAsk<T> ask) {
    return null;
  }

  /// Whether a caching store's series check asks this rule of an
  /// occurrence starting after its series source's rolling horizon
  /// (`CalendarZonedSeriesSource.rollingHorizonDays`); true, the default.
  /// False for a rule the source applies itself as each occurrence comes
  /// within that horizon, as a `CalendarBookingWindowRule` answers.
  bool get appliesPastRollingHorizon {
    return true;
  }
}

/// The booking rule of a [policy]'s overlap answers: it refuses a timed
/// change or create sharing time with an entry [policy]'s
/// [CalendarEditPolicy.mayOverlap] refuses, with a
/// [CalendarScheduleOverlapRefused] naming the entry. Its refusals come in
/// [compareCalendarEntries]' order of the refused entries, whatever order
/// its reader visits them in.
///
/// [NoOverlapsPolicy] and [NoResourceOverlapsPolicy] surface one over
/// themselves among their [bookingRules]. The edit rules drop every one
/// their policy surfaces and, where its [CalendarEditPolicy.allowsOverlaps]
/// is false, ask one over their policy itself, first among their booking
/// rules (`CalendarEditRules.overlapRule`), so a combined policy's overlap
/// rules join into one, which asks the combined policy's
/// [CalendarEditPolicy.mayOverlap], and a host policy that answers the
/// overlap questions itself is asked them through it.
///
/// Its range ([rangeOf]) is the candidate's own times: null where
/// [allowsOverlaps] is true or the candidate's end is not after its start,
/// and under [refusesOverlapsByResource] where the candidate books no
/// resource; over the candidate's resources under
/// [refusesOverlapsByResource], and over every entry
/// ([CalendarBookingRange.everyEntry]) otherwise. So an unread day of the
/// candidate's times refuses it as a [CalendarScheduleUnreadDays].
///
/// As a policy it answers the overlap questions as [policy] does and limits
/// nothing else.
///
/// Two compare equal where their runtime types and policies are.
final class CalendarOverlapRule<T> extends CalendarBookingRule<T> {
  /// The rule of [policy]'s overlap answers. It reads [policy]'s
  /// [CalendarEditPolicy.allowsOverlaps] once and, where that is false, its
  /// [CalendarEditPolicy.refusesOverlapsByResource] once; it checks nothing
  /// and throws nothing.
  CalendarOverlapRule(CalendarEditPolicy<T> policy)
    : this._read(policy, policy.allowsOverlaps);

  CalendarOverlapRule._read(CalendarEditPolicy<T> policy, bool allowsOverlaps)
    : this._(
        policy,
        allowsOverlaps: allowsOverlaps,
        refusesOverlapsByResource:
            !allowsOverlaps && policy.refusesOverlapsByResource,
      );

  const CalendarOverlapRule._(
    this.policy, {
    required this.allowsOverlaps,
    required this.refusesOverlapsByResource,
  });

  /// The policy whose overlap answers the rule gives.
  final CalendarEditPolicy<T> policy;

  /// [policy]'s [CalendarEditPolicy.allowsOverlaps], as it answered when
  /// the rule was made.
  @override
  final bool allowsOverlaps;

  /// [policy]'s [CalendarEditPolicy.refusesOverlapsByResource], as it
  /// answered when the rule was made; false where [allowsOverlaps] is true.
  @override
  final bool refusesOverlapsByResource;

  /// [policy]'s [CalendarEditPolicy.refusesEveryOverlap], asked each time.
  @override
  bool get refusesEveryOverlap {
    return policy.refusesEveryOverlap;
  }

  /// [policy]'s [CalendarEditPolicy.mayOverlap], asked each time.
  @override
  bool mayOverlap(
    CalendarOverlapCandidate<T> candidate,
    CalendarEntry<T> other,
  ) {
    return policy.mayOverlap(candidate, other);
  }

  /// The candidate's own times, as the class states: null where the rule
  /// does not apply, over the candidate's resources under
  /// [refusesOverlapsByResource], and over every entry otherwise.
  @override
  CalendarBookingRange? rangeOf(CalendarBookingAsk<T> ask) {
    final candidate = ask.candidate;
    if (!candidate.end.isAfter(candidate.start) ||
        !overlapRuleReads<T>(this, candidate.resources)) {
      return null;
    }
    if (refusesOverlapsByResource) {
      return CalendarBookingRange(start: candidate.start, end: candidate.end);
    }
    return CalendarBookingRange.everyEntry(
      start: candidate.start,
      end: candidate.end,
    );
  }

  /// A [CalendarScheduleOverlapRefused] for each entry [booked] visits that
  /// shares the candidate's time ([NoOverlapsPolicy.rangeSharesTime], so
  /// never an all-day one) and that [policy]'s
  /// [CalendarEditPolicy.mayOverlap] refuses, in [compareCalendarEntries]'
  /// order of the refused entries, whatever order [booked] visits them in,
  /// in an unmodifiable list; [CalendarBookingAnswer.admitted] where it
  /// refuses none. It asks [policy] in the order visited.
  @override
  CalendarBookingAnswer answerOf(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  ) {
    final candidate = ask.candidate;
    List<CalendarScheduleProblem>? refusals;
    booked.visit((other) {
      if (NoOverlapsPolicy.rangeSharesTime(
            candidate.start,
            candidate.end,
            other,
          ) &&
          refusesSharing<T>(this, candidate, other)) {
        (refusals ??= <CalendarScheduleProblem>[]).add(
          CalendarScheduleOverlapRefused<T>(other),
        );
      }
      return false;
    });
    final found = refusals;
    if (found == null) {
      return CalendarBookingAnswer.admitted;
    }
    if (found.length > 1) {
      found.sort(_compareOverlapRefusals);
    }
    return CalendarBookingAnswer(
      refusals: List<CalendarScheduleProblem>.unmodifiable(found),
    );
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarOverlapRule<T> &&
        other.policy == policy;
  }

  @override
  int get hashCode {
    return Object.hash(runtimeType, policy);
  }

  @override
  String toString() {
    return "CalendarOverlapRule($policy)";
  }
}

/// [compareCalendarEntries] of the entries [a] and [b] refuse an overlap
/// with, each a [CalendarScheduleOverlapRefused].
int _compareOverlapRefusals(
  CalendarScheduleProblem a,
  CalendarScheduleProblem b,
) {
  return compareCalendarEntries(
    (a as CalendarScheduleOverlapRefused<Object?>).other,
    (b as CalendarScheduleOverlapRefused<Object?>).other,
  );
}

/// The overlap rule over [policy], whose [CalendarEditPolicy.allowsOverlaps]
/// the caller read false and whose
/// [CalendarEditPolicy.refusesOverlapsByResource] it read as
/// [refusesOverlapsByResource]: it reads nothing of [policy].
CalendarOverlapRule<T> overlapRuleOf<T>(
  CalendarEditPolicy<T> policy, {
  required bool refusesOverlapsByResource,
}) {
  return CalendarOverlapRule<T>._(
    policy,
    allowsOverlaps: false,
    refusesOverlapsByResource: refusesOverlapsByResource,
  );
}

/// Whether [rule] names a range for a timed candidate booking [resources]
/// whose end is after its start: false where it allows overlaps, and under
/// its per-resource answer for no resource; true otherwise.
bool overlapRuleReads<T>(
  CalendarOverlapRule<T> rule,
  Set<CalendarResource> resources,
) {
  return !rule.allowsOverlaps &&
      (!rule.refusesOverlapsByResource || resources.isNotEmpty);
}

/// Whether [rule]'s policy refuses to let [candidate] share time with
/// [other]: its [CalendarEditPolicy.mayOverlap] answers false. The core's
/// one ask of a policy's pairs.
bool refusesSharing<T>(
  CalendarOverlapRule<T> rule,
  CalendarOverlapCandidate<T> candidate,
  CalendarEntry<T> other,
) {
  return !rule.policy.mayOverlap(candidate, other);
}

/// The booking rules of [policy], whose answers on overlaps,
/// [allowsOverlaps] and [refusesOverlapsByResource], and whose
/// [bookingRules] the caller read, joined: `others`, [bookingRules] less
/// every [CalendarOverlapRule], in order, unmodifiable; and `overlapRule`,
/// null where [allowsOverlaps] is true, [policy] itself where it is an
/// overlap rule, and otherwise one over [policy] made of the answers read
/// ([overlapRuleOf]), so it reads nothing of [policy].
({CalendarOverlapRule<T>? overlapRule, List<CalendarBookingRule<T>> others})
joinedBookingRulesOf<T>(
  CalendarEditPolicy<T> policy, {
  required bool allowsOverlaps,
  required bool refusesOverlapsByResource,
  required List<CalendarBookingRule<T>> bookingRules,
}) {
  final others = List<CalendarBookingRule<T>>.unmodifiable(
    bookingRules.where((rule) {
      return rule is! CalendarOverlapRule;
    }),
  );
  if (allowsOverlaps) {
    return (overlapRule: null, others: others);
  }
  return (
    overlapRule: policy is CalendarOverlapRule<T>
        ? policy
        : overlapRuleOf<T>(
            policy,
            refusesOverlapsByResource: refusesOverlapsByResource,
          ),
    others: others,
  );
}

/// The policy [CalendarEditPolicy.all] makes of [policies].
final class _AllEditPolicies<T> extends CalendarEditPolicy<T> {
  const _AllEditPolicies(this.policies);

  /// The policies each answer asks, in order; unmodifiable.
  final List<CalendarEditPolicy<T>> policies;

  @override
  bool mayMove(CalendarEntry<T> entry, CalendarNow now) {
    for (final policy in policies) {
      if (!policy.mayMove(entry, now)) {
        return false;
      }
    }
    return true;
  }

  @override
  CalendarResizeEdges resizableEdges(CalendarEntry<T> entry, CalendarNow now) {
    var start = true;
    var end = true;
    for (final policy in policies) {
      final edges = policy.resizableEdges(entry, now);
      start = start && edges.hasStart;
      end = end && edges.hasEnd;
      if (!start && !end) {
        return CalendarResizeEdges.none;
      }
    }
    if (start) {
      return end ? CalendarResizeEdges.both : CalendarResizeEdges.start;
    }
    return CalendarResizeEdges.end;
  }

  @override
  bool mayEdit(CalendarEntry<T> entry, CalendarNow now) {
    for (final policy in policies) {
      if (!policy.mayEdit(entry, now)) {
        return false;
      }
    }
    return true;
  }

  @override
  bool mayDelete(CalendarEntry<T> entry, CalendarNow now) {
    for (final policy in policies) {
      if (!policy.mayDelete(entry, now)) {
        return false;
      }
    }
    return true;
  }

  @override
  List<CalendarScheduleProblem> refusalsOf(
    CalendarChange<T> change,
    CalendarNow now,
  ) {
    for (final policy in policies) {
      final refusals = policy.refusalsOf(change, now);
      if (refusals.isNotEmpty) {
        return refusals;
      }
    }
    return const <CalendarScheduleProblem>[];
  }

  @override
  DateTime? earliestStartOn(DateTime day, CalendarNow now) {
    final zoned = zonedDayOf(day, zoneOf(now.time));
    DateTime? latest;
    for (final policy in policies) {
      final earliest = policy.earliestStartOn(zoned, now);
      if (earliest == null) {
        return null;
      }
      if (latest == null || earliest.isAfter(latest)) {
        latest = earliest;
      }
    }
    return latest ?? zoned;
  }

  @override
  int? get dayLimit {
    int? least;
    for (final policy in policies) {
      final limit = policy.dayLimit;
      if (limit != null && (least == null || limit < least)) {
        least = limit;
      }
    }
    return least;
  }

  @override
  bool get allowsOverlaps {
    for (final policy in policies) {
      if (!policy.allowsOverlaps) {
        return false;
      }
    }
    return true;
  }

  @override
  bool get refusesEveryOverlap {
    for (final policy in policies) {
      if (!policy.allowsOverlaps && policy.refusesEveryOverlap) {
        return true;
      }
    }
    return false;
  }

  @override
  List<CalendarBookingRule<T>> get bookingRules {
    return List<CalendarBookingRule<T>>.unmodifiable(<CalendarBookingRule<T>>[
      for (final policy in policies) ...policy.bookingRules,
    ]);
  }

  @override
  bool get refusesOverlapsByResource {
    var forbids = false;
    for (final policy in policies) {
      if (policy.allowsOverlaps) {
        continue;
      }
      if (!policy.refusesOverlapsByResource) {
        return false;
      }
      forbids = true;
    }
    return forbids;
  }

  @override
  bool mayOverlap(
    CalendarOverlapCandidate<T> candidate,
    CalendarEntry<T> other,
  ) {
    for (final policy in policies) {
      if (!policy.allowsOverlaps && !policy.mayOverlap(candidate, other)) {
        return false;
      }
    }
    return true;
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is _AllEditPolicies<T> &&
        listEquals(other.policies, policies);
  }

  @override
  int get hashCode {
    return Object.hashAll(policies);
  }

  @override
  String toString() {
    return "CalendarEditPolicy.all($policies)";
  }
}
