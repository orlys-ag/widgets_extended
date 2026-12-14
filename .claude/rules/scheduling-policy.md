---
paths:
  - "lib/scheduling/policy/*.dart"
  - "lib/scheduling/policy/**/*.dart"
---

# scheduling architecture: policy

The contract of the rules that limit edits. The layer's imports are in `scheduling.md`'s table, and the conventions every layer follows in `scheduling.md` and `shared-calendar-conventions.md`.

- **Stateless answers.** A policy answers from the entries, the times and
  the boundary it is given, and holds no store and no widget.
- **The change question.** `refusalsOf` answers a change of a stored
  entry, a `CalendarChange`, with the problems that refuse it, empty where
  it admits it, and is never asked of a create; every ask in the module
  goes to it, and `admitsChange`, a host's convenience that a policy does
  not override and the module never asks, answers whether it is empty; a
  built-in policy answers const lists.
- **The overlap rule** decides whether two entries share time. It is the
  statics of `NoOverlapsPolicy`: `timesOverlap`, `rangeSharesTime` and
  `entriesShareTime`. `CalendarOverlapRule` is the booking rule over a
  policy's overlap answers, read once when it is made: it refuses a timed
  change sharing time with an entry the policy's `mayOverlap` refuses, one
  `CalendarScheduleOverlapRefused` per such entry, in
  `compareCalendarEntries`' order of those entries, whatever order its
  reader visits them in, and its range is the change's own times, over the
  change's resources under `refusesOverlapsByResource`, none where the
  change books none, and over every entry otherwise. `NoOverlapsPolicy` and `NoResourceOverlapsPolicy`
  surface one over themselves among their `bookingRules`.
- **Combined policies.** `CalendarEditPolicy.all` allows only what each of
  its policies allows: its refusals of a change are those of the first of
  its policies that refuses, and each other answer is the strictest of
  theirs.
- **Single-purpose policies.** `DayLimitPolicy` limits only the days a
  gesture's range covers, and `NoOverlapsPolicy` forbids only overlaps;
  each gives its limit to the policies it is combined with.
- **Per-resource conflicts.** `NoResourceOverlapsPolicy<T, R>` forbids two
  timed entries to share time only where they share a resource of the kind
  `R`, every kind where a host names none, so an entry booked on no
  resource conflicts with nothing; `NoOverlapsPolicy` still refuses every
  overlap whatever the resources. Its `refusesOverlapsByResource`, true, is
  a promise that `mayOverlap` allows every pair sharing no resource, under
  which each asker reads only the entries booked on the change's
  resources, through a `CalendarBookingReader`, and treats every other
  entry as absent. A change's resources reach `mayOverlap` as the
  candidate's `resources`, its entry's unless given others.
- **Booking rules.** A `CalendarBookingRule` is a policy with one range
  hook: `rangeOf` names a range around a timed change or create, null where
  the rule does not apply, and `answerOf` answers from the entries booked
  on the change's resources over it, or from every entry over it where the
  range is a `CalendarBookingRange.everyEntry`, which a
  `CalendarBookedEntries` visits in place, the changed entry left out; it
  is never asked of an all-day change. A policy's `bookingRules` surface
  its rules, which `CalendarEditPolicy.all` joins in order. The module ships
  `CalendarOverlapRule`, `CalendarBufferRule`, `CalendarCapacityRule`,
  `CalendarAvailabilityRule` and `CalendarBookingWindowRule`;
  `CalendarBufferRule` lists its `CalendarScheduleBufferRefused`s in
  `compareCalendarEntries`' order of the entries they name, whatever order
  its reader visits them in.
- **Start limits.** A rule's `startLimitsOf`, null by default, answers the
  `CalendarStartLimits` it puts on the starts of the slots a
  `CalendarStartAsk` names, the slots of the ask's day, or with no day the
  bounds on every day alone: `notBefore` names every slot starting before
  it; `notAfter`, for an ask of a day, every slot of that day starting
  after it, and for an ask of no day every slot starting on a later civil
  day than the one its clock reads at it; and `closed` every slot of the
  asked day meeting one of its stretches. They name only slots its
  `answerOf` refuses, and an answer asked after a refusal, the ask's
  `refused` given, only slots meeting its `closed` at which the rule's
  range holds the asked day. The capacity and buffer rules answer them
  only after a refusal, from the asked day's bookings alone, read through
  the ask's `bookedOver`, which tests no day.
- **Availability and booking windows.** `CalendarAvailabilityRule` holds
  each resource's `CalendarAvailability` and, where given, the calendar's,
  and refuses a change its times leave: it asks the calendar's
  availability and each of the change's resources it holds one for, by
  one map lookup each, except that a change of a stored timed entry that
  keeps its start and end, as instants, is asked only of the resources it
  adds. `CalendarBookingWindowRule` holds each resource's
  `CalendarBookingWindow`, a notice of elapsed time after now and a
  horizon of civil days after today, which a window naming a zone,
  `CalendarBookingWindow.zone`, counts on that zone's clock, and one
  naming none on the clock of the current time it is asked at, and asks a
  resource where the change
  is a create, moves the start, or adds the resource. A resource either
  rule names nothing for is not limited, and where nothing is left to ask
  its range is null. Otherwise its range is the change's own times over no
  resource, so it reads no entry and an unread day of the change refuses
  it as `CalendarScheduleUnreadDays`. Where its `fromReader` is true, the
  availability rule also reads the availability its reader holds over the
  change's own times, through `CalendarBookedEntries.visitAvailability`,
  each availability it asks there limiting the change beside its own; it
  refuses a change meeting a stretch whose availability the reader does
  not know, as a caching store over a `CalendarAvailabilitySource` does
  not on the days it marks failed, as `CalendarScheduleUnreadDays`, alone;
  and its range is then the change's own times wherever the reader may
  limit the change: any change that does not keep its times, and one that
  keeps them and adds a resource. For a create asked before a refusal, the
  availability rule's start limits close the asked day's own instants,
  from its start to the next day's, outside those its availabilities, and
  its reader's where it reads them, leave a create, where they limit it,
  with no bound, and limit nothing for an ask of no day, reading no
  availability; the window rule's put a floor at its notice and a bound
  from its horizon, each window's computed and held on the clock it counts
  its days on: the last start the horizon admits for an ask of no day and
  for an ask of a day of that clock past the horizon, and otherwise the
  last instant that clock reads a day the horizon holds, later than that
  last start where the clock goes back across midnight at the horizon's
  end.
- **Warnings.** A rule answers refusals and `CalendarScheduleWarning`s in
  a `CalendarBookingAnswer`: a warning lets the change go ahead, and every
  asker that reports a change hands its warnings to the host.
- **A range over unread days.** Before asking a rule's `answerOf`, the
  edit rules test each civil day of its range with the reader's `isRead`;
  an unread day refuses the change as `CalendarScheduleUnreadDays`, asking
  the rule nothing more, but for the schedule check's ask of the overlap
  rule, which also lists that rule's refusals of the check's overlaps. The
  overlap questions test the days of the
  overlap rule's range, the change's own times, the same way wherever they
  read through a reader: a timed change booking a resource under
  `refusesOverlapsByResource`, and every timed change under any other
  answer refusing overlaps. The schedule check refuses an unread day as
  `CalendarScheduleUnreadDays` before its refused overlaps of the days
  read, under every overlap policy, and `firstSlot` takes no slot on one:
  its walk asks `isRead` of each day a slot meets once, at the first slot
  meeting it. The policy layer reads nothing: reading those days is the store's,
  through its read-ahead or a host's prefetch.
- **The edit rules** (`CalendarEditRules`) join a policy with the hours and
  the slot length a calendar schedules in, reading the policy's day limit
  and its answers on overlaps, `allowsOverlaps` and
  `refusesOverlapsByResource`, once, when made. They answer whether the
  hours and the policy admit a change's times, where the day limit holds a
  range, and which slot a create booking a set of resources takes. They
  read the policy's `bookingRules` once too, and join them: they drop every
  `CalendarOverlapRule` among them and, where `allowsOverlaps` is false,
  ask one over the policy itself first, their `overlapRule`, made of the
  answers they read, so a combined policy's overlap rules join into one and
  a policy that answers the overlap questions itself is asked them through
  it; the rest are their `otherBookingRules`. `admitsBooking` and
  `bookingAnswerOf` ask the overlap rule, then the others in order, through
  one internal booking path, listing another rule's
  `CalendarScheduleUnreadDays` equal to the overlap rule's once; with
  `withOverlapRule: false` they ask the others alone, as a caller that
  tests overlaps itself does. `firstSlot` asks the others only where told
  the time. Its walk of a day, which the slot search keeps for a resource's
  day, reads the entries its slots are tested against once, at its first
  slot reaching the entry test, of the walk's day alone, and tests each
  later slot of that day alone against those of them sharing it, in the
  order the read gave them; a slot reaching another day is tested against
  its own read. It asks each other rule's start limits before its first
  slot and passes over, asking nothing, each slot they name, and asks them
  again at the rule's first refusal whose range holds the day, answering
  that refusal, in place of `answerOf`, at each later slot meeting their
  `closed` where the rule's range holds the day.
  A booking rule's `appliesPastRollingHorizon`, true by default and false
  for `CalendarBookingWindowRule`, answers whether a caching store's series
  check asks it of an occurrence past its series source's rolling booking
  horizon. `rulesPastRollingHorizon`, internal to the module, makes of
  rules the same rules less the booking rules answering it false, every
  other booking rule kept in order, which that check asks there; they
  leave out only those rules' answers, so they ask the policy every other
  question as the rules they are made of do, and they equal no rules the
  constructor makes.
- **The schedule check** (`CalendarScheduleCheck`) decides nothing
  itself: it reports a policy's refusals of a stored entry's change as
  given, and for every other rule names which answer of the edit rules or
  their policy refused, as a `CalendarScheduleProblem`, a class hierarchy
  the module and a host grow. Under `refusesOverlapsByResource` its
  overlaps and its next free range read only the entries booked on the
  schedule's resources, through the booking reader it is given or else
  from its others; otherwise they read its others alone, whatever reader
  it is given. Each read leaves out the stored entry. Its overlaps come in
  `compareCalendarEntries`' order, whatever order its others or its reader
  give them. Its unread days and refused overlaps are the edit rules'
  overlap rule's answer through the
  booking path's report form, over a reader of its overlaps that visits
  each whatever its days, its unread days those of the booking reader
  where it is given: each overlap is asked with one candidate booking the
  schedule's resources, as `firstSlot` asks each pair of its walk. It
  reports the other booking rules' refusals after the refused overlaps,
  through the booking path, and their warnings beside the problems.
- **The history lock** keeps the past as it is: before its boundary, the
  start of today or the time of day now rounded up to a whole minute, no
  entry moves, resizes or is created. An entry that ends at the boundary or
  before it neither changes, in its times or its kind, nor is deleted; of
  one that starts before it and ends after it, only the end changes, never
  to the boundary or before it, its kind stays, and it is not deleted. Its
  refusals of a change name why: for an entry from the boundary on, a start
  before it is a past day where it lies before today or the boundary lies
  on a later day than today, and before the earliest start otherwise; for
  one in progress, a moved start, or else a changed kind, each followed by
  an end in the past where the end is at the boundary or before it, which
  alone refuses a change that keeps both; and for one that has ended, any
  change is locked.
