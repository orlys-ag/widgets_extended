/// The edit rules: an edit policy joined with the hours and the slot
/// length a calendar schedules in, which answer what a view's gestures
/// and creates may give an entry.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../dates/calendar_dates.dart';
import '../entries/calendar_entry.dart';
import '../entries/calendar_resource.dart';
import 'booking.dart';
import 'edit_policy.dart';
import 'schedule_problem.dart';
import 'slot_walk.dart';

/// Where a new entry may start on [day]: [earliest], what
/// [CalendarEditPolicy.earliestStartOn] answered for it, and the times a
/// create on [day] reads from that answer.
@immutable
final class CalendarEarliestStart {
  /// The start [earliest] that a policy gave [day], the start of a day on
  /// its clock, a local one or a `TZDateTime`'s, held as the same instant
  /// on [day]'s clock ([CalendarDates.inZone]): a `TZDateTime` of a
  /// `TZDateTime` [day]'s zone, and a local time beside a plain [day],
  /// whatever clock [earliest] is given on, a plain UTC time or a
  /// `TZDateTime` of another zone included. [day] is kept as given.
  ///
  /// Throws an [ArgumentError], in every build, naming `day` for a [day]
  /// that is not the start of its day on its clock
  /// ([CalendarDates.isDayStart]), and for a plain UTC one, which names no
  /// clock.
  CalendarEarliestStart(this.day, DateTime? earliest)
    : earliest = earliest == null
          ? null
          : CalendarDates.inZone(earliest, zone: zoneOf(day, "day")) {
    refusePlainUtc(day, "day");
    if (!CalendarDates.isDayStart(day)) {
      throw ArgumentError.value(
        day,
        "day",
        "An earliest start's day is the start of a day on its clock",
      );
    }
  }

  /// The day the answer is for, the start of a day on its clock, a local
  /// one or a zone's.
  final DateTime day;

  /// The answer, on [day]'s clock, a local time or a `TZDateTime` of
  /// [day]'s zone: [day] or an instant before it for no limit, an instant on
  /// [day] after its start, and null or an instant on a later day where no
  /// new entry may start on [day].
  final DateTime? earliest;

  /// Whether no new entry may start on [day]: [earliest] is null or on a
  /// later day.
  bool get closesDay {
    final earliest = this.earliest;
    return earliest == null ||
        CalendarDates.dayNumber(earliest) > CalendarDates.dayNumber(day);
  }

  /// Whether a new entry may start at [day]'s start, as an all-day one
  /// does: [earliest] is [day]'s start or before it.
  bool get admitsDayStart {
    final earliest = this.earliest;
    return earliest != null && !earliest.isAfter(day);
  }

  /// The instant whose occurrence a range starting on [day] takes its
  /// times in where [day]'s clock repeats them
  /// ([CalendarDates.timeAtWallMinute]), and which
  /// [CalendarEditRules.firstSlot] reads the day's clock in where its caller
  /// names no occurrence: [earliest] where it lies after [day]'s start, and
  /// null otherwise.
  DateTime? get occurrence {
    final earliest = this.earliest;
    return earliest != null && earliest.isAfter(day) ? earliest : null;
  }

  /// The first wall minute ([CalendarDates.wallMinuteOf]) a start may
  /// take: [day]'s minute 0 where [admitsDayStart], the next day's minute
  /// 0 where [closesDay], and otherwise [earliest]'s, one more where it
  /// lies inside a minute, since a minute any part of which has passed is
  /// past.
  int get firstWallMinute {
    final number = CalendarDates.dayNumber(day);
    final earliest = this.earliest;
    if (earliest == null || CalendarDates.dayNumber(earliest) > number) {
      return (number + 1) * CalendarDates.minutesPerDay;
    }
    if (!earliest.isAfter(day)) {
      return number * CalendarDates.minutesPerDay;
    }
    final passed =
        earliest.second > 0 ||
        earliest.millisecond > 0 ||
        earliest.microsecond > 0;
    return CalendarDates.wallMinuteOf(earliest) + (passed ? 1 : 0);
  }

  /// The minute of [day] from which the slots of [slotMinutes] from
  /// midnight start no earlier than [earliest]:
  /// [CalendarDates.minutesPerDay] where [closesDay], and otherwise
  /// [firstWallMinute]'s minute of the day, rounded up to the slot grid.
  int firstSlotMinute(int slotMinutes) {
    if (closesDay) {
      return CalendarDates.minutesPerDay;
    }
    final minute =
        firstWallMinute -
        CalendarDates.dayNumber(day) * CalendarDates.minutesPerDay;
    return (minute + slotMinutes - 1) ~/ slotMinutes * slotMinutes;
  }

  @override
  bool operator ==(Object other) {
    return other is CalendarEarliestStart &&
        sameTime(other.day, day) &&
        sameTime(other.earliest, earliest);
  }

  @override
  int get hashCode {
    return Object.hash(day, earliest);
  }

  @override
  String toString() {
    return "CalendarEarliestStart(${CalendarDates.isoDate(day)}, $earliest)";
  }
}

/// A [policy] joined with the [hours] a calendar schedules in and the
/// length of its slots, [slotMinutes]: the answers a view asks of a change
/// to an entry and of a create, each asking [policy] what it needs and
/// nothing more.
///
/// It reads [CalendarEditPolicy.dayLimit] and
/// [CalendarEditPolicy.allowsOverlaps] once, when it is made, and no answer
/// of its own reads them again, while [firstSlot] asks each pair through
/// [overlapRule] where [allowsOverlaps] is false, which asks the policy's
/// [CalendarEditPolicy.mayOverlap], whose default answers
/// [CalendarEditPolicy.allowsOverlaps]. It holds no
/// entries: an answer that tests entries takes them. Where [allowsOverlaps]
/// is false, [admitsBooking] and [bookingAnswerOf] ask [overlapRule], one
/// over the policy, first among the booking rules, so they refuse a change
/// sharing time with an entry the policy refuses; a view, which tests
/// whether a change shares time with another entry itself, from what it
/// shows, asks them with `withOverlapRule: false`, the rules beside
/// [overlapRule] ([otherBookingRules]) alone.
///
/// A `CalendarView` and its views make their rules of its `editPolicy`,
/// or an [UnrestrictedEditPolicy] where that is null, its store's hours,
/// which its build requires on the grid of its slots, and its step, its
/// `snapMinutes` or, where that is null, its `slotMinutes`, as
/// [slotMinutes]; a host that makes rules of the same three gets the
/// answers the calendar gives.
///
/// Two compare equal where their type arguments, policies, hours and slot
/// lengths do, and where both or neither leave out the booking rules
/// answering `CalendarBookingRule.appliesPastRollingHorizon` false.
@immutable
final class CalendarEditRules<T> {
  /// The rules of [policy] in [hours] and slots of [slotMinutes], reading
  /// the policy's day limit and its answer on overlaps now.
  ///
  /// Throws an [ArgumentError], in every build, naming the first of these
  /// that it does not take: `slotMinutes`, one that
  /// `CalendarDates.slotMinuteChoices` does not hold; `hours`, hours off
  /// the grid of its slots ([CalendarDayHours.isOnSlotsOf]); and `policy`,
  /// a policy whose [CalendarEditPolicy.dayLimit] is under 1.
  CalendarEditRules({
    required CalendarEditPolicy<T> policy,
    required CalendarDayHours hours,
    required int slotMinutes,
  }) : this._read(
         policy,
         hours,
         slotMinutes,
         policy.dayLimit,
         policy.allowsOverlaps,
         policy.refusesOverlapsByResource,
         policy.bookingRules,
       );

  /// The rules of [policy] and the four answers the constructor read of it
  /// once, its booking rules joined ([joinedBookingRulesOf]).
  CalendarEditRules._read(
    CalendarEditPolicy<T> policy,
    CalendarDayHours hours,
    int slotMinutes,
    int? dayLimit,
    bool allowsOverlaps,
    bool refusesOverlapsByResource,
    List<CalendarBookingRule<T>> bookingRules,
  ) : this._(
        policy,
        hours,
        slotMinutes,
        dayLimit,
        allowsOverlaps,
        refusesOverlapsByResource,
        joinedBookingRulesOf<T>(
          policy,
          allowsOverlaps: allowsOverlaps,
          refusesOverlapsByResource: refusesOverlapsByResource,
          bookingRules: bookingRules,
        ),
      );

  CalendarEditRules._(
    this.policy,
    this.hours,
    this.slotMinutes,
    this.dayLimit,
    this.allowsOverlaps,
    this.refusesOverlapsByResource,
    ({CalendarOverlapRule<T>? overlapRule, List<CalendarBookingRule<T>> others})
    joined, {
    bool pastRollingHorizon = false,
  }) : overlapRule = joined.overlapRule,
       otherBookingRules = joined.others,
       bookingRules = joined.overlapRule == null
           ? joined.others
           : List<CalendarBookingRule<T>>.unmodifiable(<CalendarBookingRule<T>>[
               joined.overlapRule!,
               ...joined.others,
             ]),
       _pastRollingHorizon = pastRollingHorizon {
    if (!CalendarDates.slotMinuteChoices.contains(slotMinutes)) {
      throw ArgumentError.value(
        slotMinutes,
        "slotMinutes",
        "is not one of ${CalendarDates.slotMinuteChoices}",
      );
    }
    if (!hours.isOnSlotsOf(slotMinutes)) {
      throw ArgumentError.value(
        hours,
        "hours",
        "do not start and end on the grid of $slotMinutes-minute slots",
      );
    }
    final limit = dayLimit;
    if (limit != null && limit < 1) {
      throw ArgumentError.value(
        policy,
        "policy",
        "gives a dayLimit, $limit, under 1",
      );
    }
  }

  /// The policy these rules ask.
  final CalendarEditPolicy<T> policy;

  /// The hours a timed change must lie in ([CalendarDayHours.holdsTimes]).
  final CalendarDayHours hours;

  /// The length of one slot, in minutes, which a create's search steps by.
  final int slotMinutes;

  /// [policy]'s [CalendarEditPolicy.dayLimit], as it answered when these
  /// rules were made: null or at least 1.
  final int? dayLimit;

  /// [policy]'s [CalendarEditPolicy.allowsOverlaps], as it answered when
  /// these rules were made.
  final bool allowsOverlaps;

  /// [policy]'s [CalendarEditPolicy.refusesOverlapsByResource], as it
  /// answered when these rules were made: where true, the overlap questions
  /// of [firstSlot] read only the entries booked on the create's resources.
  final bool refusesOverlapsByResource;

  /// The booking rules these rules ask: [overlapRule] first where there is
  /// one, then [otherBookingRules]; unmodifiable. [admitsBooking] and
  /// [bookingAnswerOf] ask them.
  final List<CalendarBookingRule<T>> bookingRules;

  /// The one overlap rule these rules ask, over [policy]: null where
  /// [allowsOverlaps] is true; [policy] itself where it is a
  /// [CalendarOverlapRule]; and otherwise one over [policy] made of the
  /// answers on overlaps these rules read, so it reads nothing more and
  /// asks [policy]'s [CalendarEditPolicy.mayOverlap]. Every
  /// [CalendarOverlapRule] [policy] surfaces among its
  /// [CalendarEditPolicy.bookingRules] is dropped, so a combined policy's
  /// overlap rules join into this one, and a policy that answers the
  /// overlap questions itself and surfaces none is asked them through it.
  final CalendarOverlapRule<T>? overlapRule;

  /// [policy]'s [CalendarEditPolicy.bookingRules], as it answered when
  /// these rules were made, less every [CalendarOverlapRule], in order;
  /// unmodifiable. A view that tests overlaps itself asks them alone,
  /// passing `withOverlapRule: false` to [admitsBooking] and
  /// [bookingAnswerOf], and [firstSlot] asks them where it is told the
  /// time. In the rules a caching store's series check asks of an
  /// occurrence past its series source's rolling booking horizon, those
  /// less each answering `CalendarBookingRule.appliesPastRollingHorizon`
  /// false.
  final List<CalendarBookingRule<T>> otherBookingRules;

  /// Whether these rules leave out the booking rules of [policy] answering
  /// `CalendarBookingRule.appliesPastRollingHorizon` false
  /// ([rulesPastRollingHorizon]).
  final bool _pastRollingHorizon;

  /// The rules of [policy] in [hours] and slots of [slotMinutes]: these
  /// rules where all three equal theirs; where only [policy] does, these
  /// rules' policy in the new hours and slots, with the day limit, the
  /// answers on overlaps and the booking rules these rules read, so asking
  /// nothing; and otherwise
  /// new rules, which read them of [policy].
  ///
  /// Throws an [ArgumentError], in every build, as the constructor does,
  /// for the [slotMinutes], the [hours] or the [policy] of the rules it
  /// makes.
  CalendarEditRules<T> updated({
    required CalendarEditPolicy<T> policy,
    required CalendarDayHours hours,
    required int slotMinutes,
  }) {
    if (policy != this.policy) {
      return CalendarEditRules<T>(
        policy: policy,
        hours: hours,
        slotMinutes: slotMinutes,
      );
    }
    if (hours == this.hours && slotMinutes == this.slotMinutes) {
      return this;
    }
    return CalendarEditRules<T>._(
      this.policy,
      hours,
      slotMinutes,
      dayLimit,
      allowsOverlaps,
      refusesOverlapsByResource,
      (overlapRule: overlapRule, others: otherBookingRules),
      pastRollingHorizon: _pastRollingHorizon,
    );
  }

  /// Whether [entry] may take the times [start] to [end] at [now], all-day
  /// where [isAllDay] and timed otherwise, as the caller tells it: the
  /// [hours] hold them ([CalendarDayHours.holdsTimes]), as they hold every
  /// all-day range and a timed one only within them, and [policy] refuses
  /// the change of that kind with no problem
  /// ([CalendarEditPolicy.refusalsOf]). Where the hours hold the times it
  /// builds one [CalendarChange] and asks the policy about it once; where
  /// they refuse, it builds none and asks nothing. It tests neither the day
  /// limit ([coversAtMost]) nor whether the times share time with another
  /// entry ([allowsOverlaps]).
  bool admitsTimes(
    CalendarEntry<T> entry,
    DateTime start,
    DateTime end,
    CalendarNow now, {
    required bool isAllDay,
  }) {
    if (!hours.holdsTimes(start, end, isAllDay: isAllDay)) {
      return false;
    }
    return policy
        .refusalsOf(
          CalendarChange<T>(
            entry: entry,
            start: start,
            end: end,
            isAllDay: isAllDay,
          ),
          now,
        )
        .isEmpty;
  }

  /// Whether no rule of [bookingRules] refuses the timed change or create
  /// [candidate] at [now], reading the entries booked through [booked]: it
  /// asks the rules in order up to the first that refuses, as
  /// [bookingAnswerOf] asks each, and with no rules answers true, reading
  /// nothing. Where [withOverlapRule] is false it asks [otherBookingRules]
  /// alone, as a caller that tests overlaps itself does. A rule that throws
  /// throws out of it.
  bool admitsBooking(
    CalendarOverlapCandidate<T> candidate,
    CalendarBookingReader<T> booked,
    CalendarNow now, {
    bool withOverlapRule = true,
  }) {
    return bookingRulesAdmit<T>(
      withOverlapRule ? overlapRule : null,
      otherBookingRules,
      candidate,
      booked,
      now,
      candidate.entry?.id,
    );
  }

  /// What every rule of [bookingRules] answers of the timed change or
  /// create [candidate] at [now], reading the entries booked through
  /// [booked]: their refusals and their warnings, each joined in the rules'
  /// order, [overlapRule]'s first, less a [CalendarScheduleUnreadDays] of
  /// another rule equal to one [overlapRule] answered, which names the
  /// same unread days; [CalendarBookingAnswer.admitted] where none answers
  /// any. Where [withOverlapRule] is false it asks [otherBookingRules]
  /// alone, as a caller that tests overlaps itself does.
  ///
  /// It makes one [CalendarBookingAsk] of [candidate] and [now], and asks
  /// each rule's [CalendarBookingRule.rangeOf]: a rule whose range is null
  /// does not apply. For a range, it tests each civil day from the range's
  /// start's to the last the range covers with [booked]'s
  /// [CalendarBookingReader.isRead]; where one is unread, the rule's
  /// refusal is a [CalendarScheduleUnreadDays] of the first and the last
  /// unread day, and its [CalendarBookingRule.answerOf] is not asked.
  /// Otherwise it asks [CalendarBookingRule.answerOf] with the entries
  /// booked over the range ([CalendarBookedEntries]) on the candidate's
  /// resources the range names, or on all of them where it names none, or
  /// every entry over it whatever its resources where the range reads
  /// every entry ([CalendarBookingRange.everyEntry]), the candidate's entry
  /// left out. A rule that throws throws out of it.
  CalendarBookingAnswer bookingAnswerOf(
    CalendarOverlapCandidate<T> candidate,
    CalendarBookingReader<T> booked,
    CalendarNow now, {
    bool withOverlapRule = true,
  }) {
    return bookingRulesAnswerOf<T>(
      withOverlapRule ? overlapRule : null,
      otherBookingRules,
      candidate,
      booked,
      now,
      candidate.entry?.id,
    );
  }

  /// Whether the range from [start] to [end] covers at most [dayLimit]
  /// days, counting each day it has any part of; every range does with no
  /// limit.
  bool coversAtMost(DateTime start, DateTime end) {
    final limit = dayLimit;
    return limit == null ||
        CalendarDates.lastDayNumberOf(start, end) -
                CalendarDates.dayNumber(start) +
                1 <=
            limit;
  }

  /// The range from [start] to [end], all-day where [isAllDay] and timed
  /// otherwise, as the caller tells it, held at [dayLimit]'s days: with
  /// [atEnd] its end moved, and otherwise its start. An all-day range ends
  /// at the start of the day after the limit's last day, or starts at the
  /// start of its first; a timed one ends at the hours' end on the limit's
  /// last day, the next day's start where they end at 24:00, or starts at
  /// the hours' start on its first, the day's start where they start at
  /// 00:00, so a held slot range ends or starts on a slot the hours hold.
  /// The held time is on [start]'s clock. Null where that is a time the
  /// clock skips; the range itself with no limit.
  ({DateTime start, DateTime end})? heldToLimit(
    DateTime start,
    DateTime end, {
    required bool atEnd,
    required bool isAllDay,
  }) {
    final limit = dayLimit;
    if (limit == null) {
      return (start: start, end: end);
    }
    final zone = zoneOf(start);
    if (atEnd) {
      final lastDay = CalendarDates.dayNumber(start) + limit - 1;
      final held = isAllDay
          ? CalendarDates.dateOfDayNumber(lastDay + 1, zone: zone)
          : CalendarDates.endAtWallMinute(
              lastDay * CalendarDates.minutesPerDay + hours.end,
              zone: zone,
            );
      return held == null ? null : (start: start, end: held);
    }
    final firstDay = CalendarDates.lastDayNumberOf(start, end) - limit + 1;
    final held = isAllDay || hours.start == 0
        ? CalendarDates.dateOfDayNumber(firstDay, zone: zone)
        : CalendarDates.timeAtWallMinute(
            firstDay * CalendarDates.minutesPerDay + hours.start,
            zone: zone,
          );
    return held == null ? null : (start: held, end: end);
  }

  /// Where a new entry may start on [day], a day's start, at [now]: asks
  /// [policy] once ([CalendarEditPolicy.earliestStartOn]). Under a [now]
  /// whose time carries a zone, a plain [day] is read as that date's day
  /// start in the zone, before [policy] is asked, and the policy's answer
  /// is read as an instant on that day's clock, whatever clock it is given
  /// on ([CalendarEarliestStart]).
  CalendarEarliestStart earliestStartOn(DateTime day, CalendarNow now) {
    final zoned = zonedDayOf(day, zoneOf(now.time));
    return CalendarEarliestStart(zoned, policy.earliestStartOn(zoned, now));
  }

  /// Where a create on [day], a day's start, may start at [now]: the
  /// earliest start of [day] ([earliestStartOn]), moved to the current time
  /// ([CalendarNow.timeOnToday]) where [notBeforeNow], [day] is [now]'s
  /// today ([CalendarNow.today]) and that start lies before it. A start
  /// that closes the day is kept, so the day stays closed. [createSlotOn]
  /// and `CalendarStoreSlotSearch` take a create's start from it, and
  /// [firstSlot] from it with no other argument gives the first slot of the
  /// hours a create there could take, asking no rule.
  CalendarEarliestStart createStartOn(
    DateTime day,
    CalendarNow now, {
    bool notBeforeNow = false,
  }) {
    final start = earliestStartOn(day, now);
    final earliest = start.earliest;
    if (notBeforeNow &&
        earliest != null &&
        CalendarDates.dayNumber(start.day) ==
            CalendarDates.dayNumber(now.today) &&
        earliest.isBefore(now.timeOnToday)) {
      return CalendarEarliestStart(start.day, now.timeOnToday);
    }
    return start;
  }

  /// The first slot of [slotMinutes] on [start]'s day that a new entry may
  /// take: from the latest of [from], the [hours]' start and [start]'s
  /// first slot minute ([CalendarEarliestStart.firstSlotMinute]), the first
  /// slot ending by the earlier of [until] and the hours' end, whose
  /// start and end the day's clock reads, each in [start]'s occurrence
  /// ([CalendarEarliestStart.occurrence]), that the entries of [clearOf]
  /// sharing its time ([NoOverlapsPolicy.rangeSharesTime]) leave it, as the
  /// next paragraph gives; null where none is, as on a day [start] closes.
  /// [from] and [until] are minutes of the day.
  ///
  /// Where [allowsOverlaps] is true every entry of [clearOf] that shares a
  /// slot's time blocks the slot, unasked. Where it is false the slot is the
  /// first that no entry of [clearOf] shares, where one is; where none is,
  /// the first whose sharing entries [policy] all lets it share
  /// ([CalendarEditPolicy.mayOverlap], asked through [overlapRule]); and
  /// null where neither is. It asks about the entries sharing a slot's time
  /// in turn, up to the first it refuses, with one candidate of the slot's
  /// times and no entry per slot it asks about, and asks nothing once it
  /// holds a slot whose sharing entries the policy all allows. So under a
  /// policy that does not override [CalendarEditPolicy.mayOverlap], whose
  /// default then answers false, every such entry blocks the slot too.
  ///
  /// A slot is [lengthMinutes] of wall-clock time, [slotMinutes] where it
  /// is null, and the search steps by [slotMinutes] whatever its length
  /// ([CalendarDates.timeAtWallMinute]), so on a day whose clock repeats a
  /// stretch, one from the stretch's first pass to a time after the
  /// stretch's end lasts that stretch longer, and one from the first pass
  /// to the stretch's end ends with that pass, as the clock goes back.
  /// Where [elapsedMinutes] is given, a slot lasts that many minutes of
  /// elapsed time instead, its end its start plus them, and ends by [until]
  /// where its wall span ([CalendarDates.wallSpanOf]) does, so one across
  /// the instant a clock goes back or skips ahead lasts its length too.
  ///
  /// Where [occurrence] is given, the search reads the day's clock in its
  /// occurrence in place of [start]'s, and the slots start from the first
  /// wall minute in that occurrence not before [start]'s earliest start
  /// ([CalendarDates.firstWallMinuteNotBefore]), rounded up to the slot
  /// grid: the day's 24:00 where [start] closes the day, and its minute 0
  /// where it admits the day's start. Where the clock reads the earliest
  /// start once, that is [CalendarEarliestStart.firstSlotMinute].
  ///
  /// Where [throughSecondPass] is true and the search reads the first pass
  /// of a stretch the day's clock repeats, from [start]'s earliest start
  /// and a [from] that lie before the stretch's end, it reads the stretch's
  /// second pass once the first pass's slots are done, before the slots
  /// after the stretch, so the slots come in the order of their starts'
  /// instants, and of two slots as the paragraph on [allowsOverlaps] weighs
  /// them the earlier in time wins. The second pass's slots start from the
  /// latest of the hours' start, the stretch's start and the first wall
  /// minute in that pass not before [start]'s earliest start, rounded up to
  /// the slot grid, whatever [from] names, as each of them is after every
  /// first-pass start; so an earliest start in the first pass after its
  /// last slot, which rounds up to the stretch's end, still gets the second
  /// pass. Where it is false, the search reads the one occurrence above, as
  /// a caller that searches each pass on its own asks.
  ///
  /// Where [admits] is given, a slot it refuses is passed over: it is asked
  /// of each slot the entries of [clearOf] leave, one no entry shares or one
  /// taken as the paragraph on [allowsOverlaps] allows, in turn, before the
  /// slot is taken.
  ///
  /// The create books [resources], none where it is null: each candidate
  /// the search asks [policy] about carries them. Where
  /// [refusesOverlapsByResource], the entries a slot is tested against are
  /// only those booked on [resources]: those [booked] visits over the slot
  /// (`CalendarBookingReader.visitBooked`), or with no [booked] those of
  /// [clearOf] booked on one of them; every other entry is absent to the
  /// search, so a create booked on no resource takes the first slot. Where
  /// [overlapRule] names a range for the create, under
  /// [refusesOverlapsByResource] one booking a resource and under any other
  /// answer every create, a slot on a day [booked] has not read
  /// ([CalendarBookingReader.isRead]) is not free, as the overlap rule's
  /// range over that day is refused as unread. The
  /// entry [excludedId] names, a stored entry the create's times change,
  /// is never tested, by the overlap test or by a rule's reads. Where
  /// [changing] is given, the search is for a slot of that stored entry's
  /// change: each candidate carries it, so [policy] and
  /// [otherBookingRules] answer each slot as they answer that change, and
  /// it is never tested, as [excludedId] would name it.
  ///
  /// Where [now] is given and [otherBookingRules] is not empty, a slot
  /// they refuse is passed over, asked as [admitsBooking] asks them with
  /// `withOverlapRule: false`, after the overlap test, which answers the
  /// overlap questions in [overlapRule]'s place, and after [admits], with a
  /// candidate of the slot's times and [resources], reading through
  /// [booked], or with none through a
  /// [CalendarBookingReader.of] of [clearOf] that holds [start]'s day
  /// alone, so a rule whose range passes that day is refused as unread.
  /// With no [now] no rule is asked. Each slot tested builds at most one
  /// candidate, shared by its overlap and rule asks.
  ///
  /// Where it asks the rules, it asks each of [otherBookingRules] its start
  /// limits ([CalendarBookingRule.startLimitsOf]) once before the first
  /// slot, and passes over, before anything is asked of it, [admits]
  /// included, a slot they name, which the rule refuses: one starting before
  /// the latest `notBefore`, after the earliest `notAfter`, or meeting a
  /// stretch of a rule's `closed`. Where they leave no start of the day,
  /// nor of a later pass its clock reads past the next day's start, it
  /// tests no slot. It asks a rule's limits once more at the first refusal
  /// its [CalendarBookingRule.answerOf] answers whose range holds the day,
  /// and over a later slot meeting their `closed`, where the rule's range
  /// holds the day, asks the rule's range and tests its days but answers
  /// that refusal in place of [CalendarBookingRule.answerOf].
  ///
  /// Throws an [ArgumentError], in every build, for a [lengthMinutes] or
  /// an [elapsedMinutes] under 1, and for an [elapsedMinutes] given beside
  /// a [lengthMinutes].
  ({DateTime start, DateTime end})? firstSlot(
    CalendarEarliestStart start, {
    Iterable<CalendarEntry<T>> clearOf = const <Never>[],
    int? from,
    int? until,
    int? lengthMinutes,
    DateTime? occurrence,
    int? elapsedMinutes,
    bool Function(DateTime start, DateTime end)? admits,
    bool throughSecondPass = false,
    Set<CalendarResource>? resources,
    CalendarBookingReader<T>? booked,
    CalendarNow? now,
    String? excludedId,
    CalendarEntry<T>? changing,
  }) {
    return _firstSlot(
      start,
      clearOf: clearOf,
      from: from,
      until: until,
      lengthMinutes: lengthMinutes,
      occurrence: occurrence,
      elapsedMinutes: elapsedMinutes,
      admits: admits,
      throughSecondPass: throughSecondPass,
      resources: resources,
      booked: booked,
      now: now,
      excludedId: excludedId,
      changing: changing,
    );
  }

  /// [firstSlot] of the same arguments, whose search tests no slot starting
  /// after [lastStart] where it is given (`firstReadableSlot`), and where
  /// [takesShared] is false answers only a slot no entry shares, never the
  /// one whose sharing entries [policy] all allows. Where
  /// [sharesWhereAllowed] and [allowsOverlaps], every entry is one [policy]
  /// allows, so the slot it answers where none is free is the first the
  /// rules admit sharing time with any.
  ({DateTime start, DateTime end})? _firstSlot(
    CalendarEarliestStart start, {
    Iterable<CalendarEntry<T>> clearOf = const <Never>[],
    int? from,
    int? until,
    int? lengthMinutes,
    DateTime? occurrence,
    int? elapsedMinutes,
    bool Function(DateTime start, DateTime end)? admits,
    bool throughSecondPass = false,
    Set<CalendarResource>? resources,
    CalendarBookingReader<T>? booked,
    CalendarNow? now,
    String? excludedId,
    CalendarEntry<T>? changing,
    DateTime? lastStart,
    bool takesShared = true,
    bool sharesWhereAllowed = false,
    SlotWalk<T>? walk,
  }) {
    if (lengthMinutes != null && lengthMinutes < 1) {
      throw ArgumentError.value(lengthMinutes, "lengthMinutes", "is under 1");
    }
    if (elapsedMinutes != null) {
      if (elapsedMinutes < 1) {
        throw ArgumentError.value(
          elapsedMinutes,
          "elapsedMinutes",
          "is under 1",
        );
      }
      if (lengthMinutes != null) {
        throw ArgumentError.value(
          elapsedMinutes,
          "elapsedMinutes",
          "is given beside lengthMinutes, $lengthMinutes",
        );
      }
    }
    final created = resources ?? const <CalendarResource>{};
    final excluded = changing?.id ?? excludedId;
    final slotWalk =
        walk ??
        slotWalkOf<T>(
          this,
          start.day,
          clearOf: clearOf,
          resources: created,
          booked: booked,
          now: now,
          changing: changing,
          excludedId: excluded,
        );
    final limitsLast = slotWalk.notAfter;
    final walkLastStart =
        limitsLast == null ||
            (lastStart != null && lastStart.isBefore(limitsLast))
        ? lastStart
        : limitsLast;
    if (!slotWalk.leavesAStart(lastStart)) {
      return null;
    }
    final floor = occurrence == null
        ? start.firstSlotMinute(slotMinutes)
        : _firstSlotMinuteIn(start, occurrence);
    final reading = occurrence ?? start.occurrence;
    final secondPass = throughSecondPass
        ? _secondPassOf(start, reading, from)
        : null;
    final overlapRule = this.overlapRule;
    // The first slot whose sharing entries the policy all allows, which the
    // scan holds while it looks on for a slot no entry shares.
    ({DateTime start, DateTime end})? held;
    // The slot [blocks] tests, its one candidate, built at its first ask,
    // and whether an entry the policy lets it share shares it; set per
    // slot, so the one [blocks] closure serves every slot.
    late DateTime slotStart;
    late DateTime slotEnd;
    CalendarOverlapCandidate<T>? candidate;
    var sharesAllowed = false;
    CalendarOverlapCandidate<T> candidateOfSlot() {
      return candidate ??= CalendarOverlapCandidate<T>(
        start: slotStart,
        end: slotEnd,
        entry: changing,
        resources: created,
      );
    }

    // Whether [other] blocks the slot: true ends the test there.
    bool blocks(CalendarEntry<T> other) {
      if (excluded != null && other.id == excluded) {
        return false;
      }
      if (!NoOverlapsPolicy.rangeSharesTime(slotStart, slotEnd, other)) {
        return false;
      }
      if (held != null || allowsOverlaps && !sharesWhereAllowed) {
        return true;
      }
      if (overlapRule != null &&
          refusesSharing<T>(overlapRule, candidateOfSlot(), other)) {
        return true;
      }
      sharesAllowed = true;
      return false;
    }

    final free = firstReadableSlot(
      start.day,
      math.max(math.max(from ?? hours.start, hours.start), floor),
      math.min(until ?? hours.end, hours.end),
      slotMinutes,
      length: elapsedMinutes ?? lengthMinutes,
      elapsed: elapsedMinutes != null,
      occurrence: reading,
      secondPass: secondPass,
      lastStart: walkLastStart,
      isFree: (start, end) {
        if (!slotWalk.admitsStart(start, end) ||
            slotWalk.unreadAt(start, end)) {
          return false;
        }
        slotStart = start;
        slotEnd = end;
        candidate = null;
        sharesAllowed = false;
        if (slotWalk.blocked(start, end, blocks)) {
          return false;
        }
        if (admits != null && !admits(start, end)) {
          return false;
        }
        final ruleReader = slotWalk.ruleReader;
        if (ruleReader != null &&
            !bookingRulesAdmit<T>(
              null,
              otherBookingRules,
              candidateOfSlot(),
              ruleReader,
              now!,
              excluded,
              walk: slotWalk,
            )) {
          return false;
        }
        if (sharesAllowed) {
          held = (start: start, end: end);
          return false;
        }
        return true;
      },
    );
    return free ?? (takesShared ? held : null);
  }

  /// The slot a create on [day], a day's start, takes at [now], as a long
  /// press on a day in a month creates: from where the create may start
  /// ([createStartOn]), the first slot no entry of [entries], the entries
  /// on [day], shares, or where none is, the first sharing time only with
  /// entries [policy] lets a create share: every entry where
  /// [allowsOverlaps], and otherwise those its
  /// [CalendarEditPolicy.mayOverlap] allows. Each is a slot whose times the
  /// clock reads, so none starts before that start, and the slots are
  /// tried in the order of their instants: where [day]'s clock repeats a
  /// stretch, from that start's occurrence, and from the first pass on
  /// through the second before the time after the stretch. The start is
  /// not before the current time where [notBeforeNow].
  ///
  /// The search books [resources], reads through [booked] and is told
  /// [now], as [firstSlot] states, so each slot it takes is one the rules
  /// admit: it passes over a slot [otherBookingRules] refuse, and where
  /// [overlapRule] names a range for the create over one on a day [booked]
  /// has not read.
  /// Null where the rules admit no slot from that start, as on a day the
  /// policy closes, one whose entries leave no slot the policy lets a
  /// create share, or one whose slots the booking rules all refuse.
  ({DateTime start, DateTime end})? createSlotOn(
    DateTime day,
    CalendarNow now, {
    Iterable<CalendarEntry<T>> entries = const <Never>[],
    bool notBeforeNow = false,
    Set<CalendarResource>? resources,
    CalendarBookingReader<T>? booked,
  }) {
    final start = createStartOn(day, now, notBeforeNow: notBeforeNow);
    return _firstSlot(
      start,
      clearOf: entries,
      throughSecondPass: true,
      resources: resources,
      booked: booked,
      now: now,
      sharesWhereAllowed: true,
    );
  }

  /// The second pass [firstSlot] reads after the first, of a search of
  /// [start]'s day that reads its clock in [reading]'s occurrence from its
  /// minute [from], where given: the instant the second pass starts
  /// ([CalendarDates.clockGoesBackOn]) and the minute its slots start from no
  /// earlier than, the later of the hours' start and the earliest start's floor
  /// in that pass. Null where the clock does not go back, where [start] closes
  /// the day, where the search reads the second pass already, and where [from]
  /// lies at the stretch's end or after it, so that every second-pass start is
  /// before the search's first; an earliest start there leaves the pass no
  /// slot, as its floor in the pass lies there too. It decides on those, not on
  /// the search's own first minute, which rounding up to the slot grid can
  /// carry from a first-pass time to the stretch's end.
  ({DateTime at, int from})? _secondPassOf(
    CalendarEarliestStart start,
    DateTime? reading,
    int? from,
  ) {
    if (start.closesDay) {
      return null;
    }
    final at = CalendarDates.clockGoesBackOn(start.day);
    if (at == null) {
      return null;
    }
    final stretchStart =
        CalendarDates.dayNumber(start.day) * CalendarDates.minutesPerDay +
        CalendarDates.minuteOfDay(at);
    final read = CalendarDates.timeAtWallMinute(
      stretchStart,
      from: reading,
      zone: zoneOf(start.day),
    );
    if (read == null || !read.isBefore(at)) {
      return null;
    }
    final stretchEnd =
        CalendarDates.minuteOfDay(at) +
        CalendarDates.repeatedStretchOf(start.day).inMinutes;
    if (from != null && from >= stretchEnd) {
      return null;
    }
    return (at: at, from: math.max(hours.start, _firstSlotMinuteIn(start, at)));
  }

  /// The minute of [start]'s day from which the slots of [slotMinutes]
  /// start no earlier than its earliest start, read in [occurrence]'s
  /// occurrence: [CalendarDates.minutesPerDay] where it closes the day, 0
  /// where it admits the day's start, and otherwise the first wall minute
  /// in that occurrence not before the earliest start, rounded up to the
  /// slot grid.
  int _firstSlotMinuteIn(CalendarEarliestStart start, DateTime occurrence) {
    if (start.closesDay) {
      return CalendarDates.minutesPerDay;
    }
    if (start.admitsDayStart) {
      return 0;
    }
    final minute =
        CalendarDates.firstWallMinuteNotBefore(
          start.earliest!,
          from: occurrence,
        ) -
        CalendarDates.dayNumber(start.day) * CalendarDates.minutesPerDay;
    return (minute + slotMinutes - 1) ~/ slotMinutes * slotMinutes;
  }

  @override
  bool operator ==(Object other) {
    return other.runtimeType == runtimeType &&
        other is CalendarEditRules<T> &&
        other.policy == policy &&
        other.hours == hours &&
        other.slotMinutes == slotMinutes &&
        other._pastRollingHorizon == _pastRollingHorizon;
  }

  @override
  int get hashCode {
    return Object.hash(policy, hours, slotMinutes, _pastRollingHorizon);
  }

  @override
  String toString() {
    return "CalendarEditRules($policy, $hours, $slotMinutes-minute slots)";
  }
}

/// Whether neither [overlapRule], where given, nor a rule of [others]
/// refuses the timed change or create [candidate] at [now], reading through
/// [reader] less the entry [excludedId] names: the booking path
/// [CalendarEditRules.admitsBooking] takes, and the one
/// [CalendarEditRules.firstSlot] and the slot search take with their
/// [walk]. It asks [overlapRule] first, then [others] in order, up to the
/// first that refuses, each as [bookingRuleAnswerOf] does, and with no
/// rules answers true, reading nothing. Given [walk], whose rules are
/// [others], it asks the rule at each index with the walk's stand-in for
/// its `answerOf` ([SlotWalk.answeringOf]). A rule that throws throws out
/// of it.
bool bookingRulesAdmit<T>(
  CalendarOverlapRule<T>? overlapRule,
  List<CalendarBookingRule<T>> others,
  CalendarOverlapCandidate<T> candidate,
  CalendarBookingReader<T> reader,
  CalendarNow now,
  String? excludedId, {
  SlotWalk<T>? walk,
}) {
  assert(walk == null || identical(walk.rules, others));
  if (overlapRule == null && others.isEmpty) {
    return true;
  }
  final ask = CalendarBookingAsk<T>(candidate: candidate, now: now);
  if (overlapRule != null) {
    final answer = bookingRuleAnswerOf<T>(overlapRule, ask, reader, excludedId);
    if (answer != null && answer.refuses) {
      return false;
    }
  }
  for (var index = 0; index < others.length; index++) {
    final answer = bookingRuleAnswerOf<T>(
      others[index],
      ask,
      reader,
      excludedId,
      answering: walk?.answeringOf(index),
    );
    if (answer != null && answer.refuses) {
      return false;
    }
  }
  return true;
}

/// What [overlapRule], where given, and every rule of [others] answer of
/// the timed change or create [candidate] at [now], reading through
/// [reader] less the entry [excludedId] names: their refusals and their
/// warnings, [overlapRule]'s first, then each other rule's in order, each
/// rule asked as [bookingRuleAnswerOf] does, less a refusal of another rule
/// that is a [CalendarScheduleUnreadDays] equal to one [overlapRule]
/// answered: the overlap rule's range is the change's own times, as are a
/// capacity rule's and an availability rule's, and the days a reader has
/// not read are one fact. The other rules' equal refusals are all kept.
/// [CalendarBookingAnswer.admitted] where none answers any. The booking
/// path [CalendarEditRules.bookingAnswerOf] takes. A rule that throws
/// throws out of it.
CalendarBookingAnswer bookingRulesAnswerOf<T>(
  CalendarOverlapRule<T>? overlapRule,
  List<CalendarBookingRule<T>> others,
  CalendarOverlapCandidate<T> candidate,
  CalendarBookingReader<T> reader,
  CalendarNow now,
  String? excludedId,
) {
  if (overlapRule == null && others.isEmpty) {
    return CalendarBookingAnswer.admitted;
  }
  final ask = CalendarBookingAsk<T>(candidate: candidate, now: now);
  List<CalendarScheduleProblem>? refusals;
  List<CalendarScheduleWarning>? warnings;
  // The unread days the overlap rule answered, which another rule's equal
  // refusal names again.
  CalendarScheduleUnreadDays? overlapUnread;
  if (overlapRule != null) {
    final answer = bookingRuleAnswerOf<T>(overlapRule, ask, reader, excludedId);
    if (answer != null) {
      for (final refusal in answer.refusals) {
        if (refusal is CalendarScheduleUnreadDays) {
          overlapUnread = refusal;
        }
        (refusals ??= <CalendarScheduleProblem>[]).add(refusal);
      }
      if (answer.warnings.isNotEmpty) {
        (warnings ??= <CalendarScheduleWarning>[]).addAll(answer.warnings);
      }
    }
  }
  for (final rule in others) {
    final answer = bookingRuleAnswerOf<T>(rule, ask, reader, excludedId);
    if (answer == null) {
      continue;
    }
    for (final refusal in answer.refusals) {
      if (overlapUnread != null && refusal == overlapUnread) {
        continue;
      }
      (refusals ??= <CalendarScheduleProblem>[]).add(refusal);
    }
    if (answer.warnings.isNotEmpty) {
      (warnings ??= <CalendarScheduleWarning>[]).addAll(answer.warnings);
    }
  }
  if (refusals == null && warnings == null) {
    return CalendarBookingAnswer.admitted;
  }
  return CalendarBookingAnswer(
    refusals: refusals == null
        ? const <CalendarScheduleProblem>[]
        : List<CalendarScheduleProblem>.unmodifiable(refusals),
    warnings: warnings == null
        ? const <CalendarScheduleWarning>[]
        : List<CalendarScheduleWarning>.unmodifiable(warnings),
  );
}

/// [rule]'s answer of [ask], reading through [reader] less the entry
/// [excludedId] names; null where the rule does not apply, its
/// [CalendarBookingRule.rangeOf] being null. Where [reader] has not read a
/// civil day of the range ([CalendarBookingReader.isRead]), the answer is
/// a refusal of a [CalendarScheduleUnreadDays] of the first and the last
/// such day, and [CalendarBookingRule.answerOf] is not asked; otherwise
/// that answer, of the entries booked over the range
/// ([CalendarBookedEntries]) on the candidate's resources the range names,
/// or on all of them where it names none, or of every entry over it where
/// it reads every entry. Given [answering], it asks that in place of the
/// rule's `answerOf`, once the range's days are read.
///
/// Where [report] is true, the report form the schedule check asks of the
/// overlap rule, a range over an unread day answers that refusal and then
/// the refusals and warnings `answerOf` answers of the entries [reader]
/// holds over the range; where every day is read the two forms answer
/// alike.
CalendarBookingAnswer? bookingRuleAnswerOf<T>(
  CalendarBookingRule<T> rule,
  CalendarBookingAsk<T> ask,
  CalendarBookingReader<T> reader,
  String? excludedId, {
  CalendarBookingAnswer Function(
    CalendarBookingAsk<T> ask,
    CalendarBookedEntries<T> booked,
  )?
  answering,
  bool report = false,
}) {
  final range = rule.rangeOf(ask);
  if (range == null) {
    return null;
  }
  final unread = unreadDaysOf(reader, range.start, range.end);
  if (unread != null && !report) {
    return CalendarBookingAnswer(
      refusals: <CalendarScheduleProblem>[
        CalendarScheduleUnreadDays(unread.first, unread.last),
      ],
    );
  }
  final booked = CalendarBookedEntries<T>(
    reader,
    range,
    resources: bookedResourcesOf(ask.candidate.resources, range.resources),
    excludedId: excludedId,
  );
  final answer = answering == null
      ? rule.answerOf(ask, booked)
      : answering(ask, booked);
  if (unread == null) {
    return answer;
  }
  return CalendarBookingAnswer(
    refusals: List<CalendarScheduleProblem>.unmodifiable(
      <CalendarScheduleProblem>[
        CalendarScheduleUnreadDays(unread.first, unread.last),
        ...answer.refusals,
      ],
    ),
    warnings: answer.warnings,
  );
}

/// The walk of [day], a day start on its clock, under [rules]: of their
/// [CalendarEditRules.overlapRule], [CalendarEditRules.otherBookingRules]
/// and [CalendarEditRules.refusesOverlapsByResource], for a create booking
/// [resources], none where it is null, or a change of [changing], testing
/// [clearOf] or reading through [booked], told [now], the entry
/// [changing]'s id or else [excludedId] names left out. Through it
/// [CalendarEditRules.firstSlot] and the slot search make every walk.
SlotWalk<T> slotWalkOf<T>(
  CalendarEditRules<T> rules,
  DateTime day, {
  Iterable<CalendarEntry<T>> clearOf = const <Never>[],
  Set<CalendarResource>? resources,
  CalendarBookingReader<T>? booked,
  CalendarNow? now,
  CalendarEntry<T>? changing,
  String? excludedId,
}) {
  return SlotWalk<T>(
    day: day,
    resources: resources ?? const <CalendarResource>{},
    clearOf: clearOf,
    booked: booked,
    now: now,
    overlapRule: rules.overlapRule,
    rules: rules.otherBookingRules,
    byResource: rules.refusesOverlapsByResource,
    changing: changing,
    excludedId: changing?.id ?? excludedId,
  );
}

/// The first slot [rules] give from [start] alone, as
/// [CalendarEditRules.firstSlot] searches with no `from`, `until` or
/// `occurrence`, so [start] sets where the walk begins and in which
/// occurrence, lasting [elapsedMinutes] of elapsed time, testing no slot
/// that starts after [lastStart]; the walk reads the starts in the order
/// of their instants, so it asks nothing of a slot past [lastStart]. The
/// other arguments are [CalendarEditRules.firstSlot]'s. It answers only a
/// slot no entry the walk tests shares, never the slot
/// [CalendarEditRules.firstSlot] falls back to, whose sharing entries the
/// policy all allows (`CalendarEditPolicy.mayOverlap`): so a caller that
/// asks again from past each slot it answered gets the slots no entry
/// shares in the order of their starts, the walks together testing each
/// start once.
///
/// Given [walk], a walk of [start]'s day made of the same arguments
/// ([slotWalkOf]), it tests its slots through that walk, which keeps its
/// one read and its limits across the calls that hand it, each starting
/// past the last slot the one before answered.
///
/// Throws the [ArgumentError] [CalendarEditRules.firstSlot] throws for an
/// [elapsedMinutes] under 1, in every build.
({DateTime start, DateTime end})? firstSlotStartingBy<T>(
  CalendarEditRules<T> rules,
  CalendarEarliestStart start, {
  required DateTime lastStart,
  Iterable<CalendarEntry<T>> clearOf = const <Never>[],
  required int elapsedMinutes,
  bool throughSecondPass = false,
  Set<CalendarResource>? resources,
  CalendarBookingReader<T>? booked,
  CalendarNow? now,
  SlotWalk<T>? walk,
}) {
  return rules._firstSlot(
    start,
    clearOf: clearOf,
    elapsedMinutes: elapsedMinutes,
    throughSecondPass: throughSecondPass,
    resources: resources,
    booked: booked,
    now: now,
    lastStart: lastStart,
    takesShared: false,
    walk: walk,
  );
}

/// [rules] less the booking rules of their
/// [CalendarEditRules.otherBookingRules] answering
/// [CalendarBookingRule.appliesPastRollingHorizon] false, such as a
/// `CalendarBookingWindowRule`, the rules a caching store's series check
/// asks of an occurrence past its series source's rolling booking horizon:
/// [rules] itself where none answers false, and otherwise rules of
/// [rules]' policy, hours and slots, with the day limit, the answers on
/// overlaps and the [CalendarEditRules.overlapRule] [rules] read, holding
/// their other booking rules in order. Only those booking rules' answers
/// are left out: these rules ask the policy every other question as
/// [rules] do, and they equal no rules the constructor makes.
CalendarEditRules<T> rulesPastRollingHorizon<T>(CalendarEditRules<T> rules) {
  if (rules.otherBookingRules.every((rule) {
    return rule.appliesPastRollingHorizon;
  })) {
    return rules;
  }
  return CalendarEditRules<T>._(
    rules.policy,
    rules.hours,
    rules.slotMinutes,
    rules.dayLimit,
    rules.allowsOverlaps,
    rules.refusesOverlapsByResource,
    (
      overlapRule: rules.overlapRule,
      others: List<CalendarBookingRule<T>>.unmodifiable(
        rules.otherBookingRules.where((rule) {
          return rule.appliesPastRollingHorizon;
        }),
      ),
    ),
    pastRollingHorizon: true,
  );
}
