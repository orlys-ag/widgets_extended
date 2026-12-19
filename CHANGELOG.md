## 0.0.36

- Added `calendar`, experimental: its API may change in any release, a patch
release included, until it is declared stable. `CalendarView` shows a
host's entries in Agenda, Day, Week and Month views under a header that
names the month and switches between them, and `CalendarController` holds
the view, the selected day, the visible range and the zoom. An entry is a
`CalendarEntry<T>`: an id (null for a draft), a local start and an
exclusive end on whole minutes, whether it is all-day (`isAllDay`, its start
and end then local midnights), a title, a colour and the host's payload, and
its constructor throws an `ArgumentError` for a time it does not take. The
calendar reads a `CalendarStore`, such as a `MemoryCalendarStore` of
the host's entries or a `CachingCalendarStore` that reads by days and
writes through the host's `CalendarDataSource`, applies a stream of
`CalendarSourceChange`s, and reads changed days again on `invalidate` and
`refresh`. Where `editable` is true, Week's and Day's blocks move and
resize and the views' gestures pick ranges to create, reported through
`onCreateRange` (as a `CalendarCreateDetails`) and `onMoveRequest` (or,
where that is null, written through the store's `requestMove`), as an
`editPolicy` allows
(`HistoryLockPolicy`, `NoOverlapsPolicy`, `DayLimitPolicy`, combined by
`CalendarEditPolicy.all`); a host's card builder requests edits and
deletes through `onEditRequest` and `onDeleteRequest`; and where
`showsAgendaGapRows` is true too, Agenda marks each gap in the hours that
no entry covers with a dashed row whose add button reports a create. A
`CalendarThemeData`, given through a `CalendarTheme` or a
`CalendarThemeExtension`, holds every colour, text style, motion and icon
the views draw; builders replace the blocks, chips, cards, add buttons and
the loading and failure states; and `CalendarLocalizations` writes every
word. `CalendarDates` holds the civil-date helpers the calendar counts
days and minutes with, `CalendarController` the limits a pinch zooms
within, and `NoOverlapsPolicy.entriesShareTime` the policy's test of
whether two entries share time; `compareCalendarEntries` is the order a
store answers entries in. A host extends `CalendarController`, the
stores, `CalendarEditPolicy` and the localizations in classes it declares
`final` or `base`.
- Added layout hooks to `CalendarView`, which `CalendarWorkspace` passes on,
each keeping the calendar's look where it is not given. `layoutBuilder` lays
out each view from its card and its body (`CalendarLayoutDetails`), the card
coming with no room around it and no background of its own, so a host can
lay it from edge to edge; `defaultCalendarLayoutBuilder` insets it on the
rounded panel the calendar drew it on. `agendaHeaderBuilder` draws Agenda's
day headers from the day, today and the count of the day's items
(`CalendarAgendaHeaderDetails`), `agendaHeaderExtentOf` gives their height,
by which a reveal predicts a header it scrolls past, and
`defaultCalendarAgendaHeaderBuilder` is the header built in.
`agendaHeaderGap` keeps room between a day's header and its first row, and
the build throws an `ArgumentError` for a gap that is negative or not
finite.
- The calendar's public values and `CalendarView`'s parameters throw an
`ArgumentError` naming the value, in a release build as in a debug one,
for a value they do not take: `CalendarWeekdaySet.of` and `startingOn` (a
weekday set holds a weekday), `CalendarDayHours`, `DayLimitPolicy`,
`CalendarEditRules`, `CalendarEarliestStart`, `CalendarCreateRange`,
`CalendarMoveRequest`, `CalendarDaysChanged`, `CalendarShownEntry`,
`CalendarThemeData` and its `copyWith`, `CalendarController`'s constructor
and zoom setters, and a `CalendarView` whose store's hours lie off the grid
of its `slotMinutes` or whose `editPolicy` gives a `dayLimit` under 1. Their
constructors are not const; `CalendarDayHours.allDay`,
`CalendarWeekdaySet.all` and `.workweek`, and `CalendarThemeData.builtIn`
are const values.
`CalendarNow` and `CalendarEarliestStart` take a UTC time as its local time,
the same instant, so a `CalendarView.clock` reading UTC marks the local day.
- Added `scheduling`, experimental as the calendar is: its API may change in
any release, a patch release included, until it is declared stable. Its
barrel, `package:widgets_extended/scheduling/scheduling.dart`, gives an app
the core the calendar builds on, without the calendar: `CalendarEntry` and
the `CalendarDataSource` contract with its `CalendarSourceChange`s, the edit
policies and `CalendarEditRules`, the stores, the civil-date helpers of
`CalendarDates`, `CalendarCreateRange` and `CalendarHourLabelFormat`.
`package:widgets_extended/calendar/calendar.dart` and
`package:widgets_extended/widgets_extended.dart` still export every name moved
there. These helpers become public: `CalendarDates.addMonths`,
`CalendarDates.daysBetween`, `CalendarDates.firstWallMinuteNotBefore`,
`CalendarDates.isDayStart`, `CalendarDates.isoDate`, `CalendarDates.isoTime`,
`CalendarDates.lastWallMinuteNotAfter`, `CalendarDates.nextShownDay`,
`CalendarDates.pieceOn`, `CalendarDates.rangeEndAtWallMinute`,
`CalendarDates.repeatedStretchOf`, `CalendarDates.shownDayNear`,
`CalendarDates.shownDaysOfWeek`, `CalendarDates.wallSpanOf`,
`CalendarDates.weekdayColumnOfDay`, `NoOverlapsPolicy.timesOverlap` and
`NoOverlapsPolicy.rangeSharesTime`, and `CalendarMonthGrid`, the weeks one
month occupies over the weekdays a `CalendarWeekdaySet` shows.
`CalendarDates.nextShownDay` throws an `ArgumentError` naming `direction`, in
every build, for a direction of 0.
- Added resources, booking rules and warnings to `scheduling`. An entry
carries the `resources` it is booked on, a set of an app's `CalendarResource`
kinds, compared by kind and id and empty by default, which both stores keep
and answer by resource from a per-resource index through
`CalendarBookingReader.visitBooked`. `NoResourceOverlapsPolicy` refuses two
timed entries that share time only where they share a resource of its kind, so
an entry booked on no resource conflicts with nothing, and its
`refusesOverlapsByResource` lets every asker read only the entries booked on a
change's resources. A `CalendarBookingRule` is a policy with one range hook:
`rangeOf` names a range around a timed change or create, and `answerOf`
answers from the entries booked on the change's resources over it with
refusals and `CalendarScheduleWarning`s, which let a change go ahead; a range
over a day the reader has not read refuses as `CalendarScheduleUnreadDays`,
asking the rule nothing. The module ships `CalendarBufferRule` and
`CalendarCapacityRule`, which refuse with `CalendarScheduleBufferRefused` and
`CalendarScheduleCapacityRefused`. `CalendarView.createResources` names the
resources each create books, which Week's and Day's create gestures, Agenda's
add buttons, Month's long press and `CalendarController.createOn` test their
slots with and report as `CalendarCreateDetails.resources`; every timed gate
and create path asks the booking rules, and `CalendarMoveRequest.warnings`,
`CalendarCreateDetails.warnings`, `CalendarEditRules.bookingAnswerOf` and
`CalendarScheduleCheck.warnings` carry their warnings. In the kit,
`showCalendarEntryCreateForm` takes a draft's `resources`, the entry form
checks a schedule's resources against the store and Save keeps them,
`CalendarWorkspace` takes `createResources` and calls `onMoveWarnings` with
each written move whose request carries warnings, and
`CalendarKitLocalizations` gains `scheduleBufferRefusedMessage`,
`scheduleCapacityRefusedMessage` and `scheduleUnreadDaysMessage`.
- Added availability, booking windows and a slot search to `scheduling`. A
`CalendarAvailability` holds the hours of a resource or of the calendar:
`CalendarWeeklyHours`, one or more stretches on each weekday, and dated
exceptions folded per date in the order given, `CalendarTimeOff`,
`CalendarHoliday` and `CalendarExtraHours`, or an app's own kind extending
`CalendarDatedHours`; it reads its hours on the clock of the zone it names,
or the store's where it names none. `CalendarAvailabilityRule` refuses a
change whose times leave the calendar's availability with
`CalendarScheduleClosed`, or that of a resource it books with
`CalendarScheduleUnavailable`; `CalendarBookingWindowRule` gives each
resource a `CalendarBookingWindow`, a notice of elapsed time after now and a
horizon of days after today, and refuses with `CalendarScheduleTooSoon` and
`CalendarScheduleTooFar`. Both limit a change of a stored entry only in what
it books anew, leave a resource they hold nothing for unlimited, and read the
change's own times, so a day the reader has not read refuses as
`CalendarScheduleUnreadDays`. `CalendarEditRules.firstSlot` passes over, asking
nothing, each slot the rules' start limits name, and `CalendarTimeOff` and
`CalendarExtraHours` keep an unmodifiable copy of the stretches they are given.
On a clock going back across midnight, `firstSlot`, `createSlotOn` and the
schedule check's `nextFree` may now answer a slot of the day's repeated
stretch's later pass, past the next day's start, which every rule admits and
which they passed over beside an availability rule's windows, a booking
window's floor or its horizon's last start; and they and the slot search, on
a clock other than a booking window's, may now answer a slot after the
window's horizon's last start at which the window's clock, gone back across
midnight, reads its horizon's last day again.
A booking rule's `CalendarBookingRule.startLimitsOf`, null by default,
answers the `CalendarStartLimits` it puts on the starts of the slots a
`CalendarStartAsk` names, naming only slots its `answerOf` refuses: a
`notBefore` before which no slot starts, a `notAfter` after which no slot of
the asked day starts, or for an ask of no day past whose civil day on its
clock none does, and `closed` stretches of the asked day that no slot meets.
The availability rule closes a create's day outside its availability, the
window rule bounds a create's starts by its notice and its horizon, each
window's bound held on the clock it counts its days on, and, asked after a
refusal, the capacity rule closes the stretches of the day its resource's
bookings fill to its capacity and the buffer rule each of the day's bookings
widened by its buffer.
A booking rule's `CalendarBookingRule.appliesPastRollingHorizon`, true by
default and false for `CalendarBookingWindowRule`, answers whether a caching
store's series check asks it of an occurrence past its series source's
rolling horizon, and that check asks the first occurrence past the booking
rules' last start that their start limits answer asked of no day.
A `CalendarSlotSearch` answers a
`CalendarSlotQuery` with the first free `CalendarSlot`s of a length booking
one of a set of resources, or none, in the order of their starts, a free slot
being one the rules admit and no entry shares; `CalendarStoreSlotSearch` is
the default over a reader and the edit rules, which searches each resource
within the hours its availability rules give and its booking windows admit,
reads the unread days it needs through the reader and waits for them, and
fails at once on a day it needs whose read failed. It tests a resource's
day's slots against the entries sharing them through one read of that day's
bookings. `CalendarView.slotSearch`
takes an app's own search, which `CalendarController.searchSlots` asks, or
the default where it is null, and the kit's `CalendarWorkspace` takes a
`slotSearch` for its calendar. `CalendarKitLocalizations` gains
`scheduleUnavailableMessage`, `scheduleClosedMessage`,
`scheduleTooSoonMessage` and `scheduleTooFarMessage`, which the entry form
shows for the new refusals.
- Added an availability source to `scheduling`. A `CalendarDataSource` that
also implements `CalendarAvailabilitySource` answers `readAvailability`
with a `CalendarSourceAvailability`, each resource's `CalendarAvailability`
and the calendar's over the device days it is asked for, and announces a
change of them as a `CalendarAvailabilityDaysChanged` or a
`CalendarAvailabilityChanged`. A `CachingCalendarStore` over such a source
asks for availability in each read, beside the entries of the same days: a
day is read once both have answered, and a failure of either fails the read
and marks its days as a failed read of entries does. The store holds each
read's availability over the days it fills and reads again the days a
change of availability names, or every day; over any other source it holds
none and ignores both changes. `CalendarBookingReader` gains
`visitAvailability`, which visits nothing by default: the store visits
what it holds, and a null availability over the days it marks
`readFailed`, and `CalendarBookedEntries` forwards it over a rule's range.
`CalendarAvailabilityRule` takes `fromReader`, false by default: where it
is true the rule also reads the availability its reader holds over a
change's times, each availability limiting the change beside the rule's own
values and a resource none gives staying unlimited, and a change meeting a
day whose availability the reader does not know is refused with
`CalendarScheduleUnreadDays`. `CalendarEditRules.firstSlot` and
`CalendarStoreSlotSearch` look for slots for such a rule within that
availability.
- Added zoned data sources to `scheduling`, for a server that keeps its
bookings on the clock of a named zone. `CalendarZonedDataSource` and, beside
it, `CalendarZonedAvailabilitySource`, interfaces extending neither
device-clock one, are asked for the days of the store's zone, stated in one
`CalendarZonedRead` of the zone, the day starts of the first and last dates
and the day start after the last, which every call of a read is given. A
write sends its entry in `TZDateTime`s of the store's zone, and every time a source
answers is a `TZDateTime` of any zone, taken at its instant, an all-day entry
on its dates; a plain `DateTime` fails the call it answers with an
`ArgumentError`. A source announces a change of days on a zone it names as a
`CalendarZonedDaysChanged`, or of its availability as a
`CalendarZonedAvailabilityDaysChanged`, which a `CachingCalendarStore` over
either kind of source, the second where the store reads availability, reads
again on the days of its own clock their instants touch, widened to their
dates; a store over a zoned source takes a `CalendarDaysChanged`, or where
it reads availability a `CalendarAvailabilityDaysChanged`, as every day
changed. A zoned source that stores series implements
`CalendarZonedSeriesSource` beside them, on the same clock, and stores each
write of series as one `CalendarZonedSeriesSourceWrite`.
`CachingCalendarStore.zoned` takes such a source with a zone it requires, and
either constructor throws an `ArgumentError` naming `dataSource` for a source
of both clocks' interfaces. `CalendarStore.allowsDeviceZone`, true by
default, answers whether the zone may be set to null; where it is false, as
over a zoned source, setting null throws an `ArgumentError`, in every build,
changing nothing. In the kit, `CalendarWorkspaceController.zoned` makes a
zoned caching store, whose zone its zones hold, and the workspace hands the
store's `allowsDeviceZone` to its settings sheet. `CalendarSettingsSheet`,
its `CalendarSettingsZoneSection` and `showCalendarSettings` take
`offersDeviceZone`, true by default, and so does `CalendarZonePanel`: where
it is false they offer no device zone and keep the chosen zone from removal,
so they report no null zone.
- Added recurrence to `scheduling`. A `CalendarSeries` repeats an entry on a
`CalendarRecurrenceRule`, an `abstract base` class a host extends through its
one hook, `firstDayFrom`, and `shiftedBy`, null by default, until its
`CalendarRecurrenceEnd`: never, on a date, or after a count of every date the
rule makes, cancelled ones included. The rule's five kinds are
`CalendarDailyRecurrence`, `CalendarWeeklyRecurrence`,
`CalendarMonthlyRecurrence`, `CalendarMonthlyWeekdayRecurrence` and
`CalendarYearlyRecurrence`, and a date a month or a year lacks makes no
occurrence. A series holds its first date, start minute and wall length on
the clock of the zone it names, or the device's, its cancelled dates and the
`CalendarOccurrenceChange`s made on one occurrence alone; a start the clock
skips moves later by the gap's length, a repeated one is its first pass, and
an occurrence lasts the series' wall minutes.
`CalendarSeries.occurrencesBetween` and `CalendarSeries.occurrenceOn` answer
its occurrences' entries, at a cost of the dates asked rather than every date
since the first, each carrying `CalendarEntry.occurrenceKey`, a
`CalendarOccurrenceKey` of the series' id and the original date, whose
`entryId` is the entry's id. `MemoryCalendarStore` takes `series`, at
construction or through its setter, a series naming no zone held as naming
the store's zone where it has one, and refuses an entry whose id names one
of their occurrences; it answers each occurrence as an
entry, filing occurrences by blocks of days as its reads reach them, and
applies `create`, `update`, `requestMove` and `requestDelete` of an
occurrence's entry to that occurrence alone. Its `onSeriesChanged`, a
`CalendarSeriesChanged`, reports each change of a series, an occurrence
write's included, and `onChanged` each write of an entry it holds as an entry.
`CalendarStore` gains `allowsSeries`, false by default, whether the store may
hold series, `storedSeries`, null by
default, and the series writes `createSeries`, `updateOccurrences` and
`deleteOccurrences`, which fail with an `UnsupportedError` unless a store
overrides them, as the in-memory store does. `updateOccurrences` takes a
`CalendarOccurrenceEdit`, an occurrence's edited entry with a
`CalendarEditScope` (`thisOccurrence`, `thisAndFollowing`, which splits the
series, or `all`) and an optional rule and ending, and `deleteOccurrences` a
`CalendarOccurrenceDelete`, an occurrence's id with a scope; the history lock bounds
every scoped write, and an occurrence keeps what was changed on it alone. Each
series write checks the occurrences it writes under a `CalendarSeriesRules`
through its `horizonDays`, `CalendarSeriesRules.defaultHorizonDays` (365)
where none is given, and completes with a `CalendarSeriesWrite` of the series
it stored, changed or ended, those it removed whole and the occurrences warned
of, or fails with a
`CalendarSeriesRefusedException` naming each refused occurrence's
`CalendarOccurrenceCheck`, changing nothing. Each new value throws an
`ArgumentError` naming a value it does not take, in every build.
`CalendarBookingWindow` takes a `zone`, on whose clock its horizon's days are
counted; a window naming none counts them on the current time's clock, as
before.
- Added a series source to `scheduling`, for a server that stores series.
A zoned source implements `CalendarZonedSeriesSource` on the object that is
its `CalendarZonedDataSource`: `readSeries`, given each read's
`CalendarZonedRead`, answers every series making a live occurrence in the
read's instants; `writeSeries` stores one `CalendarZonedSeriesSourceWrite`, the
series a write stores, changes or ends, those it removes and the entries it
detaches, whole or nothing, and answers in kind with the ids it gives, or
refuses it with a `CalendarSeriesRefusedException`; and `rollingHorizonDays`
tells how it books. Every series passing between them names a zone, and its
own changes' times are `TZDateTime`s. A source announces a change of a series
as a `CalendarSeriesPut` of the whole series or a `CalendarSeriesRemoved` of
its id, which a store over no series source ignores. A
`CachingCalendarStore.zoned` over such a source holds series: its
`allowsSeries` is true, each read asks for the read's series with its entries
and answers their occurrences as entries, and its series writes and its
`create`, `update`, `requestMove` and `requestDelete` of an occurrence's entry
each send the source one write, the series writes checking the occurrences
they write over days read through the source and asking no booking rule
whose `appliesPastRollingHorizon` is false, a booking window among them, of
an occurrence past a rolling horizon. A write naming an occurrence the store
does not hold fails with a `CalendarOccurrenceMissingException`, and one on an
occurrence of a series another write is writing with a
`CalendarWritePendingException`. A series write still waiting on a read or a
write when the store's zone is set fails with a `StateError` within that set,
which ends its occurrence's pending mark and its series' lock under the set's
one notification. The zoned constructor throws an
`ArgumentError` naming `dataSource` for a negative `rollingHorizonDays`, and
the unnamed one for a source that is also a `CalendarZonedSeriesSource`.
`CalendarStore` gains `conflictPolicy`, null by default, and
`occurrenceConflictsBetween`, the occurrences with a part in a read day of a
range that the policy refuses, each a `CalendarOccurrenceCheck`, which it
reports through the conflict report (`CalendarStoreConflictReport`); a store
that may hold no series reports none.
- Added repeating hours to `scheduling`'s availability. A
`CalendarRepeatingHours` holds a recurrence rule, a first date the rule makes,
a `CalendarRecurrenceEnd` and the stretches it adds, and
`CalendarAvailability.repeating` takes a set of them: on each date a rule makes
within its ending, its stretches join the weekday's weekly hours, and the dated
exceptions fold over that union. Its constructor throws an `ArgumentError`
naming `rule` for a first date the rule does not make and `ending` for an
ending before it, in every build, and resolves an ending after a count to its
last date once, so a read of a date asks each rule at most one `firstDayFrom`
and no count. `CalendarRecurrenceRule.countBefore` answers how many dates a
rule makes from a series' first date before a day: a walk of `firstDayFrom` by
default, arithmetic for the daily and weekly kinds, and at most one 400-year
cycle of candidate months or years for the monthly, monthly weekday and yearly
kinds. `CalendarSeries.countBefore` counts a series' dates before a date
through it, within its ending, and a store's edit of a series ending after a
count that starts after the series' first date, an edit of an occurrence and
the following ones or of all whose start the history lock moves later, and the
kit's repeat from an occurrence, count through it.
- Added the overlap booking rule to `scheduling`. A booking rule's range may
read every entry over it, whatever its resources:
`CalendarBookingRange.everyEntry` names one, its `readsEveryEntry` is true,
and `CalendarBookedEntries.visit` reads it through
`CalendarBookingReader.visitEntries`, a new member that visits nothing by
default and that every reader of the module, both stores included,
overrides; a store answers it from its index. `CalendarOverlapRule` is a
booking rule over a policy's overlap answers, refusing a timed change that
shares time with an entry the policy's `mayOverlap` refuses with a
`CalendarScheduleOverlapRefused`, over the entries booked on the change's
resources under `refusesOverlapsByResource` and over every entry
otherwise. `NoOverlapsPolicy` and `NoResourceOverlapsPolicy` list one over
themselves in their `bookingRules`, and `CalendarEditRules` drop those and
ask one over their policy, first, as their new `overlapRule`, wherever its
`allowsOverlaps` is false, a host's policy included, the others being their
new `otherBookingRules`; so `admitsBooking` and `bookingAnswerOf` now
answer overlap refusals, an unread day of the change's times among them,
listing the unread days a later rule names again once, and take
`withOverlapRule: false` to ask the other rules alone, as the views and
the kit's entry form do; a change meeting a day the reader has not read
they answer with the `CalendarScheduleUnreadDays` alone, with no overlap
of the days read, which the schedule check lists after it. The schedule check and `firstSlot` ask each pair
through the overlap rule, so under `NoOverlapsPolicy`, as under the
per-resource policy, a check through a reader that has not read a day of
its times is refused as `CalendarScheduleUnreadDays`, before the overlaps
it refuses on the days read, and `firstSlot` takes no slot there: Agenda's
adds, Month's long press and `CalendarController.createOn` refuse such a
day. The kit's entry form no
longer shows the unread-days message under Start: after the frame it reads
the days its check names unread and checks again as they arrive, and a Save
meanwhile waits for them, busy, then checks again; where a read of one of
them failed, Save sends nothing and says
`CalendarKitLocalizations.scheduleUncheckedMessage`, "The availability
couldn't be checked.", with a Retry that reads them again.
`CalendarConflictReport` reports the entries that conflict: its
`conflictsBetween` answers a `CalendarConflictQuery` of a range of days, the
occurrences alone or with `includesPlainEntries` the plain entries too, with
a `CalendarEntryConflict` of each timed entry on a read day that a policy's
booking rules, the overlap rule first, refuse as it stands, an unread day
of a rule's range among the refusals. `CalendarStoreConflictReport` is the
default over any `CalendarEntryReader` and a policy, and a store's
`occurrenceConflictsBetween` now answers through it: it asks every booking
rule of its `conflictPolicy`, and under `NoOverlapsPolicy` reports pairs
sharing no resource and occurrences booked on none.
- Added the series write template and the occurrence options query to
`scheduling`. A host's own `CalendarStore` that stores a write within the call
mixes in `CalendarSeriesTemplate`, a `base` mixin, and implements its
`commitSeriesEdit`, which stores a `CalendarSeriesEdit`, the series a write
stores, changes or ends, those it removes whole and the plain entries it
detaches, and notifies: its `createSeries`, `updateOccurrences` and
`deleteOccurrences` then refuse, check and store as those of
`MemoryCalendarStore`, which now writes through the template, while
`CachingCalendarStore` runs the same steps from its own write coordinator.
`CalendarStore` gains `occurrenceEditOptions` and `occurrenceDeleteOptions`,
which answer before a write, synchronously, changing nothing, reading no
source and asking no booking rule, the scopes under which its
`updateOccurrences` of a `CalendarOccurrenceEdit`, or its `deleteOccurrences`
of a `CalendarOccurrenceDelete`, is not refused before its check: a
`CalendarOccurrenceEditOptions` also answers whether a repeat changed from the
occurrence may be written, the days the write moves the series' dates by, and
the series' rule and ending from the occurrence on, and a
`CalendarOccurrenceDeleteOptions` the scopes alone; each is null where the
store may hold no series or holds no live occurrence of the id.
`CalendarOccurrenceEdit` takes `repeatFromOccurrence`, false by default: where
it is true, the edit's rule and ending are stated from the edited occurrence
on, an ending after a count gaining the dates the series makes before it, and
a write whose series would not make the occurrence's moved date, or whose
ending on a date lies before it, is refused with an `ArgumentError` naming
`edit`; the constructor throws an `ArgumentError` naming
`repeatFromOccurrence`, in every build, where it is true and no rule or no
ending is given. `CalendarEntry.onClockOf` answers an entry on a zone's clock,
or the device's, as a store on that clock holds it, and null where that clock
cannot hold it. The kit's entry form and workspace offer, for an occurrence's
edit, move or delete, the scopes and the rule change the store's options query
answers, the repeat field showing the repeat it answers from the occurrence
on, and state each repeat they send from the occurrence on, so a rule changed
from a later occurrence of a series ending after a count writes, under each
offered scope, the dates the repeat field showed from that occurrence on.
- Changed what a booked read of a `MemoryCalendarStore` holding series files:
its `visitBooked` files, over the blocks of days it reads, only the series
whose occurrences may book one of its resources, by the series' own resources
or those of one of its own changes, where it filed every held series, so its
cost no longer grows with the series booking other resources. So a booked read
neither expands nor throws for a series booking none of its resources, and it
visits the occurrences in the order the store filed them, which the reads
before it set, where it visited each block's in the order the store holds its
series. A range read and a `visitEntries` still expand every held series over
their blocks and throw what any held series' rule throws.
- Changed the cost of the stores' reads and series checks. A `visitBooked` or
`visitEntries` of either store examines an entry covering several of the days
it reads once, where it examined it once per day. A `CachingCalendarStore`
opens the days a read fills at the cost of the entries covering them, where it
examined every entry it held. A series write's check in a
`MemoryCalendarStore` whose rules read the store through booked reads alone,
as `NoResourceOverlapsPolicy`'s do, no longer grows with the held series
booking none of the resources they read, where it expanded every held series
over each block of days its reads reached. The store keeps what those reads
file, so after a write it holds, over the blocks of the write's horizon, the
occurrences of the held series booking the resources its check read, of every
held series where a rule reads every entry, and an update also expands over
those blocks the series it replaces, which costs more than the former check
where no other series books those resources. Both stores' series checks now read
the store through its own reads, `visitBooked`, `visitEntries`,
`entriesBetween` and `isRead`, a subclass's overrides of them included, with
the occurrences of the series the write changes or removes left out, where
they read the store's index. `MemoryCalendarStore` no longer overrides
`seriesEditChecks`, so a subclass calling `super.seriesEditChecks` reaches the
template's check, whose answers differ from the former ones only as this
bullet states. So a host subclass's overrides of those reads change what its
series check reads, as they change what its views and its conflict report
read. And an in-memory store's check expands and throws as those reads do, as
the bullet on its booked reads states; it visits the held occurrences in the
order the store filed them, before the entries the write detaches, where it
visited the detached entries first and then the held series in held order;
and it files the series an update replaces over the blocks its booked reads
reach, as any booked read of those resources does, so a throw of that series'
rule over those blocks fails the update, where the check asked that rule only
of the dates it checked. A `CachingCalendarStore` whose subclass overrides
none of those reads checks, reads and records as before.
- Changed the order of a change's refusals: `CalendarOverlapRule` and
`CalendarBufferRule` list their refusals of one change, and
`CalendarScheduleCheck.overlaps` its overlaps, in `compareCalendarEntries`'
order of the entries, whatever order the reader visits them in or the others
give them, so one change's refusals come in one order over every reader and in
both stores, a series write's refusal and the conflict report's included. The
kit's entry form, in its series refusal and schedule messages, and the
workspace, in its create refusal message, each showing one problem of a list,
name the earliest by `compareCalendarEntries` of the entries the rule of that
problem refuses, of those at its start or end for the schedule messages, where
they named the first that rule visited.
`compareCalendarEntries`, now declared beside `CalendarEntry` and shown by the
same barrels, orders an entry with no id, a create's draft, before one with an
id where the two tie on start, end and title, and two with none as equal,
where it threw.
- Changed what a series read costs a `CachingCalendarStore` over a series
source: a read answering a series otherwise than `==` to the store's copy costs
the expansion of its own days, plus, where it opens days, that of the opened
runs holding its first or last day for the value each series owes there,
whatever reads and writes are in flight, beside what its answer's comparisons
with replaced values cost, where it cost the expansion of every read day the
store held. Each other 32-day block costs, in the first later call that reads
it, the expansion of that block for the value each series owes there where the
call reads the block's days, a booked read, a conflict report, a slot search
and a series write's check included, and of the one series it names where the
call reads one occurrence, a lookup by id and an options query included, the
call reporting a throw of that expansion within it. A value a later read
replaces puts no occurrence on a day after the replacement. A read or write
sent before the replacement still finds, for each id it answers or writes that
the store does not hold, what the replaced values set on it, at one occurrence
lookup per replaced value and the expansion of each 32-day block that holds
the id and that value had not worked out, or of every block it had not worked
out where that lookup throws, each block expanded once per value. A contested
series expands the series it names over the blocks not yet worked out for it.
With no other read or write in flight, a removal ends the series' owed value
without working any of its occurrences out; so does a put whose value differs
from the record, where comparing the two throws nothing, and a series write's
answer naming one series in all,
answered or removed, where no detached entry it carries names an occurrence of
that series, nothing announced or read since the write's send set or removed
the series, no read sent since the later of that send and the record's setting
filled a day, and, for an answered series, its value differs from the record
and comparing the two throws nothing. None of them reports a throw of the value
it ends. Where such a put is refused or such an answer fails its check, the
value stays owed, its throw reported in the first call reading each of its
blocks. Every other removal, put or answer, an answer naming two series or more
among them, works the value out first. A read dropping a series as out of date
first works out the value still owed over the days it is owed on, whose
occurrences' days are among those the drop reads again.
A zone change with a read or write in flight works out every owed value over
the days it is owed on, and, with a write in flight, expands each value a later
read replaced over every 32-day block it had not worked out.
A zone change with no read or write in flight works out none of the values
reads left owed, where the new zone keeps whole-minute offsets and skips no date
whole from two days and the values' longest length before each run of days the
store holds open to as long after it, and over the times of each of their own
changes meeting those spans, and can hold every entry the store holds;
otherwise it first works every owed value out, so it is refused exactly where
the new zone cannot hold an entry that leaves held. A value it does not work
out stays owed over the days its instants lie on, until a call reads them, a
read answering the series otherwise replaces it, or a later zone change works
it out; its throw is reported once, in the call that works its block out, and
its days are not taken as changed. A read leaving
records unanswered costs the entries on its filled days. A read leaving a value
owed notifies though its other days' occurrences equal the held ones. A rule's
throw there is reported in the call that works out the block, once per block,
its days marked changed in a call of the store's own right after it, and only
over days the store expands the value over, so a value a read withholds or whose
read fails reports none over the read days outside the read that no later read
filled, nor does a value a later read replaces, whether or not a read or write
sent before the replacement is in flight, over the blocks no call worked out
before it, whose days it does not mark changed. A read failing its answer's
check reports no throw of a record it leaves unanswered, and `visitBooked`
visits the occurrences a call works out in the order it works them out.
- Added a store's time zone: a `MemoryCalendarStore` or `CachingCalendarStore`
takes a `Location` of `package:timezone`, at construction or later through its
`zone`, and files, reads, writes and limits entries on that zone's clock; with
none it runs on the device's clock as before. Timed entries read back at the
same instants as `TZDateTime`s of the zone, all-day entries stay on their
dates, and a `CalendarDataSource` keeps reading and writing device days and
plain local times. Setting another zone refiles a store's entries and notifies
once. A time whose offset in the zone has seconds fails only the operation
that holds it, with an `ArgumentError`. `CalendarEntry` and
`CalendarCreateRange` take a `TZDateTime`, `CalendarNow` and the edit policies
read a zoned time's clock, and `CalendarDates`' helpers read the clock of a
`TZDateTime`. `CalendarView` draws on its store's zone: its views file,
place and label entries and read the clock on that zone's clock, the days and
times it reports are `TZDateTime`s of the zone, and a zone given later keeps
the selected date, moves today, ends the drags in flight and moves the entries
as any store change does. Over a `CachingCalendarStore`, a store whose users
switch zones takes `readAhead: 2`, so it keeps the shown days read across a
change once its reads have answered. The package depends on `timezone`, so an
app resolves `timezone`, `http` and `path` too.
- Added `CalendarDates.inZone`, a time's instant on a zone's clock, or on the
device's with none, and `CalendarDates.loadedZones`, the zones of the loaded
database sorted by name, empty before an app loads the data. The scheduling,
calendar and package barrels show `Location`, so an app names a zone without
importing `package:timezone`; it still loads the zone data itself. Added
`CachingCalendarStore.readAhead`, 0 by default: the days a show and a retry
also read on each side of the shown range, in the same read, while the load
status follows the shown range alone. A read-ahead of 2 keeps the shown days
read across a change between any two zones once the store's reads have
answered. A negative one throws an `ArgumentError` naming `readAhead`, in every
build.
- Added `CalendarZonePanel`, an inline list from which a user picks the zone a
calendar's store draws on: the device's zone, then the zones a
`CalendarZoneController` holds, a tap reporting a zone through `onChanged`,
and behind its pill a list of every loaded zone, or of the zones given, sorted
by id and searched by city and id, where a tap adds or removes a zone. It
draws in the calendar's theme, shows each zone's offset from UTC, and takes
its words from seven `CalendarLocalizations` members with English defaults:
`deviceZoneName`, `utcOffset`, `addZonesLabel`, `searchZonesHint`,
`noZonesMessage`, `removeZoneTooltip` and `zonesBackTooltip`.
- Added `CalendarTimePicker`, an inline time panel: an Hour column, a
Minute column and on the 12-hour clock (`hourLabelFormat`) an AM/PM column,
five rows tall, each scrolling and snapping its selected row onto a pill
behind its centre row, and with `clearable` a footer of Clear, which
reports null. Its `value` is a minute after midnight on the
host's clock, 0 to 1440, where 1440 is the 24:00 that ends a day, or null
for no time. Only the times from `min` to `max` whose hour is a multiple of
`hourStep` (1 to 23, counted from midnight) and whose minute is a multiple
of `minuteStep` have rows, and 24:00 whatever `hourStep`; a time
`isEnabled` refuses draws disabled and takes no pick, and the value always
shows, selected. `showMinutes: false` hides the Minute column, so every
pick has minute 0, and `showHours: false` hides the Hour and AM/PM
columns, so the picker picks minutes within the value's hour, or `min`'s
where the value is null. A drag, a fling, a tap, a mouse wheel, the
keys or a screen reader's increase and decrease move a column, and a pick
is reported through `onChanged` once the columns come to rest; a new
`value` moves them over the theme's motion and reports nothing. The AM/PM
column takes the gestures and keys of the other columns, so Space and Enter
do not switch its half. With a null `onChanged` it takes no input. With
`hapticFeedback`, off by default, on iOS and Android a column plays a
selection click (`HapticFeedback.selectionClick`) as a drag, its landing or
a mouse wheel brings a row onto its pill; a tap, a key, Clear and a new
`value` play none. It lays
out under a parent that asks its intrinsic sizes, such as a dialog, its
columns sharing a bounded width equally and otherwise 72 logical pixels wide
each, or as wide as the AM/PM column's rows where they are wider. It draws
in the theme `CalendarTheme.of` gives and reads no Material theme, so a
Material app puts a `CalendarTheme` above it of its
`CalendarThemeExtension`'s `data` or of
`CalendarThemeExtension.fromColorScheme(scheme).data`. Its constructor
throws an `ArgumentError`, in every build, naming a `minuteStep` that does
not divide 60, an `hourStep` outside 1 to 23, a `min` or `max` outside 0 to
1440, a `max` below `min`, a `value` outside 0 to 1440, or a false
`showMinutes` while `showHours` is false. `CalendarThemeData` gains
`disabledOpacity` (0.38 built in), `timePickerRowStyle` and
`timePickerHeaderStyle`, and `CalendarLocalizations` gains eight members
with English defaults: `timePickerHourLabel`, `timePickerMinuteLabel`,
`timePickerAmPmLabel`, `timePickerAmLabel`, `timePickerPmLabel`,
`timePickerClearLabel`, `timePickerHour` and `timePickerMinute`.
- Added `CalendarController.createOn`, which reports a create on a day
through `CalendarView.onCreateRange`, as Month's long press does, in any
view and in a calendar that is not editable too: one slot, at the first free slot from the
edit policy's earliest start, and on today from the current time, with the
rect the host gives (such as its add button's) and no length chosen. On a
day the store has not read, it asks the store to read the day (`retry` of
the day where its last read failed, and otherwise `prefetch`) and reports
nothing until the read answers, then picks the slot from the entries read;
where the read fails, it reports the new `CalendarView.onCreateReadFailed`
instead. A later `createOn`, another store or controller, a new zone of
the store or the calendar leaving the tree ends that wait, reporting
nothing. It returns the host's future, or null where it reports
`onCreateRefused` instead, the day's read fails within the call or the
controller is bound to no calendar, and for a create that waits a future
that completes once the wait ends, or once the host's future does; it
changes neither the selected day nor the view.
- Added `CalendarView.snapMinutes`, the calendar's step, apart from its
slot: Week's and Day's grids draw a line across the days at the top of each
slot of `slotMinutes`, whose least height `CalendarController.minSlotHeight`
and a pinch still set, while each of their rows holds one step, which
moves, resizes and create drags snap to. A hold, or a create drag let go
where it began, picks the one step under it, not the slot holding it, and
Agenda's add button, Month's long press and `CalendarController.createOn`
create one step, the first free step from the edit policy's earliest start
rounded up to the steps' grid. So at 30-minute slots and 15-minute steps
the grids draw a line every half hour and every gesture lands on a quarter
hour. Null, the default, takes `slotMinutes`, as before. The build throws
an `ArgumentError` naming `snapMinutes`, after the one for `slotMinutes`,
for a step that `CalendarDates.slotMinuteChoices` does not hold or that
does not divide `slotMinutes`. `CalendarBlockDetails.tall` still counts
three slots.
- Week's, Day's and Month's grids keep clear the bottom inset of the
calendar's `MediaQuery`, such as a phone's home indicator, and the new
`CalendarView.bottomPadding` past it, room for a host's floating action
button: Week's and Day's last slot scrolls up past them, or ends above
them where the slots fit the grid, the row counting the entries after the
hours staying above them; and Month's weeks share the height above them.
Their builders read no bottom inset. Agenda's list, which has no end,
lets its rows pass under them. A `bottomPadding` that is negative or not
finite throws an `ArgumentError`.
- Added `CalendarController.showsSelectedDay`: false while the month picker
shows, while Agenda's or Day's calendar card, unfolded, shows another month
than the selected day's, and while its week strip, folded, has been dragged
to days without the selected day; true otherwise, on an unbound controller,
and after `goTo` of the selected day. A controller now notifies once for a
browse, a fold or the month picker where this value changes, so a host
hears a slide of the card, which notified nothing before, and a `goTo` that
brings the card back or closes the picker notifies once, as one event.
- The calendar's built-in header holds its controls in one row: after the
chevrons and the title, a Today button, a calendar icon that shows while a
tap on it would change the day the calendar shows (the selected day is
not the shown day nearest today on the store's zone clock, or the card or
the strip has moved off the selected day; the month picker alone does not
show it) and then closes the month picker and selects that day or brings
the card or the strip back to it; and at the row's end the view button. The view menu's
"Agenda", "Day", "Week" or "Month" label with its arrow became that view
button, the icon of the view shown, which a screen reader hears with the
view's name and whose menu lists each view with its icon; with one view
listed the header shows no view button, where it named the view. A custom
header receives the new controls as `CalendarHeaderDetails.onToday` and
`canGoToToday`, and their words come from a new `CalendarLocalizations`
member with an English default, `todayTooltip`. The chevrons are 32-pixel
circles around 24-pixel icons, like the Today button and the view button, and the previous chevron's circle lies at the row's start: with
`CalendarDayPicker.daysToEdges` it spans the first column's day circles.
- Added `CalendarHeaderDetails.canStepBack`, true by default: while it is
false the built-in header draws its previous chevron disabled, at the
theme's `disabledOpacity`, and takes no press on it. A `CalendarDayPicker`
that browses no further back sets it false.
- A change of view no longer resets the calendar card or the month picker.
The card opens on its month in every view, Day included, which opened it
folded into the week strip. A pick of another view or of the view shown, a
set of `CalendarController.view`, new `views` and a tap on a day in Month
keep the card folded or not, on the month a chevron or a slide moved it to
and with its strip on the days a drag moved it to; Week and Month, which
show no card, show the selected day's week or month and name its month,
leaving the card for Agenda and Day to show again as it was. An open month
picker stays open on its year, where a change of view closed it; Today
still closes it.
- Added `CalendarEditPolicy.mayOverlap`, which answers whether a change may
share time with one other entry, and `CalendarOverlapCandidate`, the change
it is asked about: its start, its end and the entry it changes, none for a
create. The views ask it only where `allowsOverlaps` is false, and only
about timed entries that share the change's times, and it defaults to
`allowsOverlaps`, so a policy that overrides only `allowsOverlaps` refuses
every pair; `CalendarEditPolicy.all` refuses where any policy that limits
overlaps refuses. Week's and Day's moves, resizes, slot presses and create
drags go over the times only of the entries it allows. A move it refuses
lands at the nearest time whose sharing entries it all allows, or goes back,
and a resize it refuses stops its dragged edge at the first entry in its way
that it refuses. Added `CalendarEditPolicy.refusesEveryOverlap`, false by
default, true for `NoOverlapsPolicy` and for `CalendarEditPolicy.all` over one:
a policy that answers true states that `mayOverlap` refuses every pair, and its
refused moves and resizes in Week and Day look for their landing only among the
times no other entry's block covers. A create drag asks, at each change of the
slot under the pointer, at a store notify and at a new minute, about the range a
release would report; it holds the range short of the entry it refuses nearest
the slot it started on, or to that slot alone where that entry shares its time,
and asks again about the held range. Agenda's add buttons and Month's long press
create at the first slot no entry shares, or where none is, at the first sharing
time only with entries it allows (`CalendarEditRules.firstSlot`), Month's where
such a slot is left. A throw of `mayOverlap` is reported as the policy's other
answers' are, and one while a create range tests its range, at a pointer move, a
store notify or a new minute, ends the range.
- `CalendarView.onCreateRange` takes a `CalendarCreateDetails`: the `range` a
create gesture picked; the `globalRect`, in global logical pixels, that the
create's mark covers on screen when it is reported, which in Week and Day is
the rect of the slots or the strip cell it marks in the column where the
gesture ended, in Agenda the gap row whose add button was pressed and in
Month the long-pressed day; and `userChoseLength`, true where a drag in Week
or Day let go of a range from one slot or strip cell to another, and false
where the calendar chose the one slot or day: a hold or a drag let go
where it began, a drag the entries around it held there, Agenda's add button
and Month's long press. The rect does not follow a later scroll; where Week's
or Day's board is not laid out at the release, as after a build of the grid
threw during the drag, it is the empty rect at the pointer.
- Agenda marks the gap row whose add button reported a create, and Month the
long-pressed day, until the future `onCreateRange` returns completes or
fails, as Week and Day mark the range they report: a later create in the view
moves the mark, an earlier create's completion leaves it, and a long press
Month refuses marks nothing. The mark is the theme's `primaryTint` edged in
its `primary`, as Week's and Day's marked strip cells are.
- On a day whose clock skips its midnight hour, as Cuba's does in March,
Week and Day draw an entry from the day's start, 01:00, from the 01:00 row,
and a create, move or resize that lands in the skipped rows requests
nothing, as one in any skipped hour does; an end at the 24:00 before it is
the day's start; and Agenda's add from the day's start, where Agenda
shows its gap rows, is labelled at 01:00, where it creates. `CalendarDates.wallMinuteOf` reads
such a day's start at the minute its clock starts,
`CalendarDates.timeAtWallMinute` answers null for its minute 0, and the new
`CalendarDates.endWallMinuteOf` and `CalendarDates.endAtWallMinute` read a
range's end, a day's 24:00 being the next day's minute 0. On a day whose
clock repeats its midnight hour, `timeAtWallMinute` keeps the later 00:00
for a `from` in the later pass, so `CalendarEditRules.firstSlot` from an
earliest start at the later 00:00 starts at the later 00:00. Week, Day and
Agenda draw an entry ending at the later 00:00 on that day to 01:00, where
the first 00:00 hour ends, whatever day it starts on;
`CalendarDayHours.holdsTimes` and `CalendarHoursException.endOutside` read
such an end at 01:00. Where Week and Day draw an end edge away from the
end's own wall time, as at the later 00:00 and for an end in a repeated
hour whose wall time is not after the start's, dragging the edge moves the
end by the minutes dragged wherever the entry then still ends at the edge,
so dragging it up shortens the entry.
On a day whose clock repeats an hour, a range from the hour's first pass
to the minute the hour ends ends with that pass, as the clock goes back: a
hold on the hour's last slot, a create drag or an end resize to that edge,
and `CalendarEditRules.firstSlot` give the slot's own minutes, so a hold on
New York's 01:45 slot gives 15 minutes, not 75, while a range to that edge
from before the hour still runs through the second pass. Where the clock
goes back from 24:00 to 23:00, as Santiago's does in April, Week and Day draw
an entry from the first 23:00 hour to a time in the second that is not
after its start to the day's 24:00, where its block holds its end grip.
`CalendarDayHours.holdsTimes` and `CalendarHoursException.endOutside` read
an end in a repeated hour whose wall time is not after the start's where
Week and Day draw it, so such an entry lies inside hours that start in the
repeated hour.
- On a day whose clock repeats a stretch, Agenda's gap rows and its marker of
the current time follow time itself rather than the minutes the clock reads.
A gap row runs from where the entries before it end to where the next one
starts, so free time between an entry in the stretch's first pass and one in
its second has its row, and the row after an entry starts where that entry
ends, in the pass it ends in; hours whose start or end falls inside the
stretch leave out the part of each pass the clock reads outside them. A gap's
add creates inside the gap, and one across the instant the clock goes back
takes its first free slot before that instant, or where none is, after it.
The marker shows once, on the row that holds the current instant. The rows'
times read the clock as before.
- In Week and Day, a 1 px rule runs across the days along the all-day
strip's top edge, under the day header, or at the grid's top in Day, and
beside the strip's first row the hour gutter reads
`CalendarLocalizations.allDay`, "All day" in English, centred on that row
and against the gutter's right edge as the hour labels are on their lines,
in their style, scaled down where it does not fit the row or the gutter,
which it does not widen. The "Less" pill that collapses an expanded strip
lies in the gutter's cell beside the strip's second row.
- In Week and Day, the all-day strip collapses only past four rows, to three
rows and a count row, so a day needing four shows them all. In the count
row each day that hides bars, and no other, shows a "+N more" chip in the
look of Month's, in a bar's place, a tap on which shows every row.
- In Week and Day, an expanded all-day strip whose rows would take more
than half the grid's height keeps the most that fit there, and never fewer
than four, under the day header, with a rule along the last; its other
rows scroll with the hours. Expanding it shows them under the kept rows,
and collapsing it brings back the time at the hours' top before the
expand.
- In Week and Day, the all-day strip's day columns continue the hours'. Each
day's strip cells take the fill of its column below, today's tint and the
weekend's background, and the rule along each day's left edge, the first
day's beside the gutter included, lies inside its column through the
strip, and from the first slot's top, or from a row counting the entries
before the hours, down through the hours and the rows counting the entries
outside them. The room above the first slot that keeps the first hour
label whole scrolls with the hours and draws only the grid's body, no
day's fill or rule, so the strip stands apart from the hours: the grid
opens with the opening hour's line that room's height under the strip,
its label whole, and once the hours scroll they pass under the strip's
bottom rule. Where a row counting the entries before the hours takes the
room's place under the strip, the grid opens with the opening hour's line
on that row's bottom edge. A bar dropped on the room becomes timed from
the first slot. Each line across the hours lies in the pixel row above its
slot's top, the hour labels are centred on those lines as drawn, the label
of the hours' end beside a row counting the entries after them on that
row's rule, in the pixel row under the hours, and a marked range's edge is
drawn over the lines.
- In Week, a bar let go with the pointer over a day's strip cell moves to
that day wherever the bar's top lies, and one let go over a day's header or
above the grid moves to that day.
- In Week and Day, the time at the top of the hours stays where it shows as
the rows above them change: when `editable` gives the empty strip its row
or takes it, a store's write or a read adds or removes strip rows, the
strip expands or collapses, or a row counting the entries before the
hours comes or goes; and when the slot length or the hours change, a time
before the new hours giving their start, and one past them the end of the
scroll.
- In Week and Day, a press on an empty slot or strip day starts a create
once held for the long-press timeout, with the platform's long-press
feedback, or, with a mouse, a stylus or a trackpad, once it moves more than
4 logical pixels, whichever comes first. A tap or a click creates nothing:
it clears the selection, as a press of a mouse, a stylus or a trackpad off
the blocks that moves no more than those 4 pixels does. Month's long press
on a day gives the same feedback.
- In Week and Day, a calendar that stops being editable ends the gestures
that edit: a move or a resize under way writes nothing, a create range
under way reports nothing, and a press made while it was editable that
has not started a create range starts none.
- In Agenda, a day selected while a drag or a fling scrolls the list is
revealed at the list's top and stays selected, rather than giving way to
the day the scroll shows.
- `package:widgets_extended/widgets_extended.dart` exports the calendar,
so an app that also imports a library declaring one of its names, as
`syncfusion_flutter_calendar` declares `CalendarController`,
`CalendarDataSource` and `CalendarView`, imports one of the two with
`hide` or a prefix.
- Added `board`: a two-axis scrolling lattice. `Board` is the widget and
`BoardController` owns the model (`addItem`, `moveItem`, `resizeItem`,
`removeItem`, `setItems`); a `BoardCellBuilder` fills every `(row, col)` cell
and a `BoardItemBuilder` builds items, which span track rectangles and may
cover many cells. `BoardAxisConfig` describes each axis with one of four
kinds: `UniformAxis`, `ExplicitAxis`, `DerivedAxis`, and `LazyContentAxis`,
which measures its tracks from cell content. A cell that builds null
contributes nothing to its track: a content-sized track none of whose cells
builds anything takes the axis's `estimate`, and a track of cells that take
no extent its `minTrackExtent`; either grows past that only where its lanes
need more. An axis given a `laneExtent` becomes the lane axis, where
overlapping items stack into lanes instead of covering each other. Axes can
freeze leading and trailing tracks (`frozenStart`, `frozenEnd`), and
`animateScrollToCell` and `jumpToCell` scroll both axes at once.
- A board cell is re-measured when its host rebuilds: a structural change, a
payload write to an item covering it, or a selection change that reaches it.
A size change the cell's content makes without its HOST rebuilding, an
animating box, an image that resolves late, or a widget that rebuilds on its
own after reading an inherited value, is applied at the host's next rebuild.
This applies only where an axis is `LazyContentAxis`, which is the only kind
measured from content.
- Added `BoardController.invalidateCellMeasurements`, which drops every
mounted cell's cached measurement and schedules one layout that re-measures
each, except a cell that shows nothing for a null builder answer. Call it
after changing something the cell builders' widgets consume and the board
cannot observe, a theme or a text scale. It costs one measuring layout per
cell it re-measures, so it is for the event and not for every frame.
- Added `RenderBoardViewport.debugCheckCellMeasurements`, off by default. With
it on, a layout re-measures every cell whose cached extent it would otherwise
use and reports, once per layout, any whose extent moved; the report repeats
while the staleness stands, because the check heals nothing.
- Added board drag-and-drop through `BoardDragConfig`. The board resolves the
drop and reports it (`onItemMoved`, `onItemResized`); the app mutates.
`BoardSnap` quantizes the target to whole tracks or to a fraction, `canDropAt`
vetoes it, `BoardDropFit` slides a refused move onto nearby free space, and
the items a drop would displace open a make-room gap that previews it.
Dragging near an edge autoscrolls. `BoardDragHandle` and
`BoardDelayedDragHandle` are the built-in handles, `resizeEdges` and
`primaryResizeEdges` choose which edges resize, and `dragProxyOpacity` and
`draggedItemOpacity` (1.0 and 0.5) fade the drag proxy and the item left
behind. `BoardDragController.movedItem` is a `ValueListenable` holding the key
a live move session holds, written at the two session edges only.
- Added board selection through `BoardSelectionConfig`: `BoardSelectionMode.cell`
selects on a tap and `.range` on a drag. The controller holds the current
`BoardSelection`.
- Added board animation timing in one `BoardAnimationStyle` over five families
(`trackResize`, `itemEnterExit`, `itemSlide`, `makeRoom`, `dropSettle`), as
`TreeAnimationStyle` already does for the tree. A family's zero or negative
duration is a kill switch.
- Added `BoardGridPainter` and `BoardBackgroundPainter`, which paint behind the
lattice from its live track geometry (`BoardGeometryView`), frozen bands
included.
- Added `Board.foreground` and `BoardForegroundPainter`, which paint over every
cell and item from the same geometry, frozen bands included. A painter that
draws for scrolled tracks clips itself to `BoardGeometryView.scrolledRegion`.
- Fix: a new `BoardDragConfig` instance, which an inline config in a parent's
`build` is on every rebuild of that parent, cancelled a live drag and rebuilt
every cell and item. `Board` now assigns it to the drag controller it has
(`BoardDragController.config` gained a setter): a live session carries on under
the new policy, and is cancelled only when `enabled` turns false or a resize
session can no longer be reported or admitted. No cell or item builder runs.
- Fix: toggling `BoardDragConfig.enabled`, the resize policy or
`buildDefaultDragHandles`, or `BoardSelectionConfig.enabled`, its mode or its
presence, re-created every item's or every cell's widgets; the selection
toggles re-created the viewport itself, and toggling `Board.drag` presence
re-created the whole scroll view and reset its scroll offset. All of these now
keep every `State`, except that drag PRESENCE still re-creates each item's
widgets. `BoardDragHandle` stays in the tree while inactive, deferring the
pointer to its child.
- The default drag handles are one zone per item: a press in an admitted edge's
band resizes that edge, anywhere else starts a move after a long press. A band
is 12 px deep as the strips were, but never more than a third of the item, so
an item shorter than 24 px with both edges admitted can be moved again.
- Fix: after the drag controller was torn down mid-session, the next session on
the same key showed the earlier session's content in the drag proxy.
- Fix: on a board axis whose direction is `AxisDirection.up` or
`AxisDirection.left`, a move landed one item-length from where it was dropped,
the default trailing resize handle sat on the item's leading edge, autoscroll
ran away from the finger, the "Move up/down/left/right" semantics actions moved
the item the other way on screen, and a committed resize, or a neighbour the
make-room gap handed off at a commit, stepped by its size change. The drag layer
now reads an item's position from its content-leading corner, which a reversed
axis paints at the item's far edge; `BoardRenderPort.leadingCornerOf` is that
conversion. `BoardResizeEdges` now documents that `leading` and `trailing` are
content edges.
- Board items now pin with frozen bands: an item whose span lies wholly inside
a frozen band on an axis stays with that band as the board scrolls, so a
frozen header row can carry items. An item that crosses a band's edge scrolls
and is covered by the band, as before. A move into or out of a band slides
from where the item painted.
- Fix: a tap on a frozen cell selected, and a drop over a frozen band landed
on, the scrolled cell hidden under the band. `trackSpaceAt`, `cellAt`,
`frozenCellAt` and `resolveDropCell` now map a point through the lattice as it
paints, frozen bands and in-flight track resizes included (`trackSpaceAt` read
the settled geometry before), `rectOfCell` reports a frozen cell where it
paints, and `itemAt` no longer returns an item a frozen cell covers. A
cell-mode tap on empty space past the lattice now selects nothing.
- Fix: `showOnScreen` on a cell hidden under a frozen band left it there; the
board now reveals into the viewport minus its bands, and never scrolls to show
a frozen cell or a pinned item.
- Fix: a frozen header on a content-sized axis that grew slid the first
scrolled row under itself; it now pushes the content down.
- `firstVisibleRow`, `lastVisibleRow`, `firstVisibleCol` and `lastVisibleCol`
now report only the scrolled tracks that show between the frozen bands, and
`BoardGeometryView.scrolledRegion` is that region's rect; frozen tracks come
from `frozenTracksOf` alone. `BoardGridPainter` clips a scrolled track to the
region, so no line or tint of a track hidden under a band shows through it.
- Drag autoscroll zones are measured from the frozen bands' inner edges, and a
pointer over a band no longer autoscrolls on that axis.
- Fix: under a fraction or free snap, moving a laned item wrote a fractional
start on the lane axis (a lane-1 event dropped in place landed at noon of its
day), and a `BoardDropFit` nudge could do the same. A laned item now moves by
whole tracks on its lane axis under every snap, landing on the track under the
finger.
- Fix: an item whose start came to one rounding step below a whole track, as
arithmetic on a fraction can in doubles, was treated as starting in the track
before: `itemsAt` listed it there and two overlapping chips stopped taking
separate lanes. The board now reads such a start as on the track, and
`BoardSnap.quantize` returns an exact whole track where a multiple of its
fraction lands on one.
- Fix: a `trackResize` curve that overshoots (`Curves.easeOutBack`) on a
shrinking content-sized track drove its painted extent below zero and threw a
negative-constraint error. The painted extent is now floored at zero; a
growing track keeps the overshoot.
- Fix: a content-sized track that changed while a track resize was in flight
hid the change until the resize ended and then stepped to it. An item entering
or leaving mid-resize, a measurement a zero `trackResize` family refuses to
animate, and a make-room gap opening on a resizing row now show at once, and
the resize in flight finishes under them. The gap no longer steps the row
when it opens.
- Fix: restyling `itemSlide` to zero stopped a `dropSettle` glide even when
`dropSettle` was set explicitly, and restyling `trackResize` to zero stopped a
drag's make-room continuation. A restyle now stops at once the motion of every
family it turns off, including one left inheriting, and of no other.
- An item move or resize with a zero or negative `duration`, or under a zero or
negative `itemSlide` family, lands at once and leaves a slide already in flight
for the item running, as the documentation now says.
- Fix: a negative board animation duration ran its animation backwards and never
ended it. A `moveItem` or `resizeItem` with a negative `duration` left the item
painted away from where it rests, and in a release build, where
`BoardAnimationStyle.debugValidate` does not run, a negative duration in the
style stranded every animation of its family. A zero or negative duration now
turns the animation off in every build mode, as zero did; a debug build still
reports a negative duration in the style.
- Fix: when an animated removal finished, the items that re-laned into its
lane stepped there; they now slide on the `itemSlide` clock.
- Fix: a drag's make-room gap jumped when its clock changed under it: a
cancel after the app restyled `makeRoom` mid-drag re-read the gap on the new
curve, and closed it on the new duration rather than on the one the drag
started with. The gap now closes on the drag's own clock, and a gap whose
clock does change continues from where it painted.
- Fix: under an overshooting `makeRoom` curve, a drop could carry a displaced
neighbour several pixels past where it lands and back. The continuation of a
drop now approaches each item's rest from where it painted and never passes
it.
- Fix: a make-room gap released a second time while it was closing, as a drag
cancelled after `canDropAt` refused its last hover releases it, restarted its
close from where it painted, over a whole duration. A gap or a resize preview
already closing now keeps the schedule its first release started.
- Fix: a drag resize's edge trailed the pointer, easing to each new size on
the `makeRoom` clock. The dragged edge now follows the pointer: the item is
painted and laid out at the size the drop would commit on the frame after the
pointer crosses each grid line, on both axes and both edges, and a drop needs
no glide on the dragged edge. What the resize causes still animates on the
`makeRoom` clock:
the neighbours it displaces, and the item's own share of a lane it starts or
stops sharing. A cancel, or a target `canDropAt` refuses, still closes the
preview on that clock from where it paints.
- Fix: `removeItem`, or a `setItems` dropping the key, on an item whose enter
was still in flight after a restyle turned `itemEnterExit` off kept the key on
the board until the next frame, against `removeItem`'s synchronous removal
under that family. Such an item is now removed within the call, as a settled
one is.
- Fix: a screen reader's explore-by-touch found the node painted underneath:
the content cell scrolled under a frozen header rather than the header, and a
cell an item covers rather than the item. The board's semantics children are
now in paint order.
- Fix: cells the board builds but does not show, in the cache region outside
the viewport or scrolled under a frozen band, were announced as visible. They
are now kept in the semantics tree flagged hidden, as a list's offscreen rows
are.
- The built-in "Move up/down/left/right" semantics actions now take their
labels from `WidgetsLocalizations`, so they follow the app's locale.
`BoardDragConfig.semanticsActionsBuilder` documents how to add resize
actions, which the board does not build in.
- Added keyboard support to `Board`. With a selection config active, the board
is a Tab stop, a cell tap focuses it, and the arrow keys move the selection by
screen direction; Shift extends a range, Home and End go to the row's ends
(with Control or Meta, the board's), and Page Up and Page Down move by the rows
in view. Each move scrolls only as far as the new cell needs. Escape cancels a
live drag. `Board.focusNode` and `Board.autofocus` are new.
- Added `Board.onKeyEvent`, which sees each key the board's focus node
receives before the board's own keys; an answer other than
`KeyEventResult.ignored` ends the key there, Escape included.
- Added `BoardController.revealCell`, which scrolls the least that shows a
cell between the frozen bands, and not at all when it already shows.
- Added `BoardController.landSwappedAxisAt`. A new axis instance keeps the
track at the scrolled region's leading edge; a landing has the next layout
put the track it names at the distance it names from the viewport's leading
edge instead, as a host that maps its tracks across the change needs.
- `addItem`, `moveItem`, `resizeItem` and `setItems` now throw an
`ArgumentError` in release builds too for a span that breaks one of
`BoardSpan`'s rules (a NaN or out-of-range fraction, a negative start, no
extent), and for a start or span above 2147483647, the largest the board
stores, before anything is written. Before, a release build registered the
key and then failed, leaving it on the board in no index, and a start or
span above 2147483647 was stored wrapped.
- `updateItem` with a payload whose key is not the key given throws a
`StateError` in release builds too, where it used to write the wrong payload.
- Fix: inside `runBatch`, an item-data notification was delivered for a key no
longer on the board, removed outright by the batch or by a listener during its
notifications; a key still animating out keeps it.
- Fix: in debug builds, the report of an intra-track item cluster on a
content-sized axis missed an item starting within a rounding step below a
track, and checked each measured track by walking every item on the board. It
now places such a start on that track, as the rest of the board does, and
reads only that track's items.
- Perf: an item spanning far more tracks than the lattice cost time and memory
per track it spanned; it now costs at most one per lattice track it covers, and
one for an item starting past the lattice.
- Fix: `UniformAxis.trackAt` threw for an infinite or NaN offset; it now clamps
as the other axes do. `DerivedAxis.extentOf` returns the extent the callback
gave, where it could round below it and below `minTrackExtent`.
- Fix: a structural listener that removed and re-added an item while
`removeItem` notified could make the re-added item slide in from where the
removed one had been. `removeItem` now installs its neighbours' slides before
it notifies.
- Fix: inside `runBatch`, a mutation after a `setItems` could miss a neighbour
it re-laned, which then stepped to its new lane instead of sliding.
- Fix: on a board with no lane axis, an item entering or leaving showed
nothing for the whole `itemEnterExit` animation and then popped. It now grows
and shrinks along the primary axis, as an item on a laned board does along the
lane axis.
- Fix: an item animating out still took taps. The pointer now reaches what lies
under it, as `itemAt` already did.
- `BoardSelectionConfig.onChanged` now documents that it is called for every
change of the selection, a programmatic `setSelection` included.
- Fix: an item lost its widget `State` when another item was added or removed
before it on the same row, when it moved to another row, and when the column
count changed. Each item's child is now keyed by the item, so its `State` follows
it; an item no longer needs a `GlobalKey` in its content for that.
- Fix: adding a key back while its exit was still running made the exiting item
vanish and a new one grow from nothing. `addItem` and `setItems` now reverse the
exit: the same item grows back from where it had shrunk to, at the pace of a full
enter, and slides to a new span if it was given one.
- Fix: removing an item that came before another on the same row, or letting its
exit finish, left the removed item's widget showing in the other item's place and
unmounted the other item's widget, cancelling a drag of it. The board now rebuilds
whenever a removal moves an item into a place built for another.
- Fix: a resize moved the dragged edge to the pointer, so pressing a resize handle
a few pixels inside the edge and releasing resized the item under a free or fine
snap. The edge now moves by how far the pointer moves.
- Fix: a tap on a resize handle, a long press released in place, or a small
drag changed an item that was off the snap grid (a 10:10 event lifted and
dropped in place moved to 10:00 under a whole-hour snap), and a tap on the edge
of an item shorter than one step made it a whole step. An item now moves along
an axis only once the drag has brought it onto a grid line or half a step along
that axis (under a free snap, once it moves; on a laned item's lane axis, once
the finger leaves its cell), a drag along one axis keeps the other where it
was, a press or lift released in place changes nothing though it is still
reported (unless `canDropAt` refuses the item where it is, when nothing is
committed or a `dropFit` may nudge it), and a resize never lengthens a short
item against the drag.
- Fix: a drop over a frozen band could land where it did not show. On a
scrolled board a track-snapped proxy in the lower half of a one-row header landed
on the first scrolled row, far above the viewport; an item that did not fit a
band landed straddling the band's edge and scrolled away; and a move or resize
beside a band could land on a row hidden under it. A move now lands in a band
when the drag proxy's centre is over the band and the item's span fits in it,
unless landing there would move the item against the drag, and otherwise where
it shows between the bands when any placement there does.
A resize's dragged edge stops
where the item still shows, unless the resized span lies wholly inside a band,
where it pins; a resize pressed through a band whose cells take no hits, onto
an item the scroll has carried under it, no longer pins the item into that band
while the pointer stays over it and content shows between the bands, so its
edge no longer jumps against the drag.
A selection under a fraction snap selects a cell of the band it
is over, or a cell that shows beside one; under any snap, a range extended into
the gap a lattice shorter than the viewport leaves above its footer ends on the
last scrolled row, where it took the footer's row; and
`BoardRenderPort.resolveDropCell` answers the nearest cell among those of the
region the point is over, where it rounded into the whole lattice. A
`BoardDropFit` nudge stays in the band the refused move was placed in, or among
placements that show, and `minFreeFraction` no longer counts tracks hidden under
a band beyond the candidates' reach, other than those between it and the refused
box. Under a `BoardDropFit`, a refused item lying wholly past the lattice's end
on either axis, as one can once its tracks are removed, is brought back onto the
board: it lands on the last row or column that holds it, or, beside a trailing
frozen band, the last on the snap's grid that starts above that band and shows,
where any does, when `canDropAt` admits it there, and is nudged from there
otherwise.
- Some drags land differently as a result. An item whose proxy's centre is over
a band it fits now pins in the band where its snapped span used to straddle the
band's edge, at any scroll offset. A tall item whose proxy's top is in a short
header but whose centre is below it lands on the row under the header instead of
in the header. A proxy whose centre is in the gap a lattice shorter than the
viewport leaves above its footer lands on the last scrolled row, where its top
used to round it into the footer. On every board, with frozen bands or none,
where the lattice's end and a whole-track snap would pull a moved item back
against the drag, the item keeps its place: an item filling the lower half of
the last row, dragged down half a row, used to move up to the row's upper half.
- A `BoardDropFit` slide reaches its whole radius. Past four steps of the snap's
grid it tries the placements flush against another item, so it lands on the
nearest placement that holds the item clear wherever it lies within the radius;
it used to stop after four steps whatever the radius asked for.
`double.infinity` is a radius that reaches every placement the drop could take
on its axis.
- A `BoardDropFit` slide measures from where the dragged item shows, not from
the cell the snap put it in, so of two free placements equally near that cell it
takes the one on the side the item leans toward. It used to take the earlier row
and the leftmost column whatever side the item was on. The slide follows the
finger across a refused cell.
- Added `BoardDropFit.clampResizes`, off by default: a resize `canDropAt`
refuses for running into another item stops its dragged edge at that item,
nearest the pointer, instead of going back.
- Added `BoardDropFit.offersOverlaps`, off by default. A refused move's slide
and a refused resize's stop ask `canDropAt` about the placements that meet
other items too, nearest first, so an app that lets an item share some items'
cells lands it at the nearest placement it admits. Through a drag, while the
board and the drag config stay the same, `canDropAt` is asked about each
placement once and its answer kept; a structural change, a new config or the
drag's end drops the kept answers.
- A drag that its `canDropAt` ends while asked, by changing the board, which
`BoardDragConfig.canDropAt` must not do, resolves no further, with
`BoardDropFit.offersOverlaps` off or on: it takes no target and no make-room
preview, and its `BoardDropFit` asks about no candidate. It used to take the
placement asked about, or the candidate its fit found, after it had ended.
- Added `BoardDragConfig.boundsOf` and `BoardDragBounds`: the rows and columns
a drag keeps an item inside. A move or a resize dragged past them stops at their
edge, as it does at the lattice's, so its target stays the placement at the
edge and a drop there lands rather than going back; a `BoardDropFit` nudge
searches only inside them, measuring from where the item shows held inside
them. On each axis a range binds only where it holds the item's span when the
drag starts.
- Fix: a move's drag proxy painted outside the board, over the widgets around
it, wherever the pointer took it. It is now clipped to the board's bounds under
`Board.clipBehavior`, with a shadow or a transform that
`BoardDragConfig.dragProxyBuilder` adds; under `Clip.none` it still follows the
pointer past them.
- Added `BoardRenderPort.trackSampleAt`, which maps a point on each axis in both
lattices the axis can paint, the frozen band's and the scrolled tracks', with the
band geometry a drop reads; `trackSpaceAt` is its painted coordinate.
- Fix: a second finger on an item being dragged cancelled the drag. It is now
ignored.
- Fix: dragging into an edge zone with the board already scrolled to its end kept
requesting a frame every vsync. Autoscroll now stops at the end and resumes when
the pointer moves.
- A board drag or a tree reorder that starts inside an autoscroll edge zone no
longer scrolls at once: that edge stays still until the pointer moves toward it
by more than 4 px from the farthest it has been from it, so an item lifted near
an edge can be carried away from it without the content moving under it. It
used to scroll from the lift, even while the item was dragged away from the
edge. A zone the lift was not in scrolls as soon as the pointer enters it, and
the board's range selection is unchanged.
- Added `autoScrollRampDuration`, 300 ms by default, to `BoardDragConfig`,
`TreeReorderController`, `TreeReorderConfig` and `SectionedReorderConfig`.
Autoscroll's speed rises by at most its maximum velocity per that duration,
from rest each time it starts, instead of jumping to the speed the pointer's
place in the zone asks for; slowing down and stopping stay immediate. One that
is not positive restores the immediate start.
- Fix: a drop target that `canDropAt` refused stayed refused while the pointer
rested on it, even after the board changed to allow it, and one it accepted stayed
accepted after the board changed to refuse it. A board change during a drag now
asks `canDropAt` again.
- Fix: `animateScrollToCell`'s `rowAlignment` and `colAlignment` now follow
`Scrollable.ensureVisible`: 1.0 puts the cell's trailing edge on the viewport's
trailing edge (it used to put the cell's leading edge there, leaving the cell off
screen) and 0.5 centres the cell. 0.0, the default, is unchanged. With
`avoidFrozenTracks` the alignment is inside the region between the frozen bands.
- Fix: `animateScrollToCell` completed true when a later `jumpToCell` or
`revealCell`, or the user scrolling, took the position before it arrived. It now
completes false then, as its documentation says.
- Fix: when `frozenStart` and `frozenEnd` together exceed an axis's track count,
`animateScrollToCell` with `avoidFrozenTracks` counted the tracks the two bands
share in its trailing inset, so with a non-zero alignment it scrolled to a
different offset. The shared tracks now count only in the leading band, as the
board paints them.
- Fix: assigning `BoardController.rows` or `columns` a new config that wraps the
same content-sized axis with the same lane settings discarded every measurement,
and a scrolled board jumped to other rows. The measurements are now kept unless
the axis or its lane geometry changed.
- Fix: a content-sized row took the height of its tallest cell in view, so it
shrank when that cell scrolled out sideways and everything below it moved. It now
keeps the height of the tallest cell measured in it until that cell is measured
again or `invalidateCellMeasurements` is called.
- Fix: in debug builds, an item lying within one track of a content-sized axis
with no lane axis threw from inside layout, and every later layout failed even
after the item was removed. The error is now reported once per layout and the
board recovers when the item goes.
- Fix: a cell or item whose builder started returning null failed the next paint
with a framework assertion. The board now drops it cleanly.
- Fix: with range selection on (the default mode), a touch drag over the cells
selected a range instead of scrolling the board. Touch now starts a range after a
long press; a mouse, stylus or trackpad still starts one as soon as it moves.
- `BoardController.laneOf`, `laneCountOf` and `laneSpanOf` return null for a key
that is not on the board, as `spanOf` and `itemOf` do; they used to return the
values of an unlaned item, 0, 1 and 1, which a real lane 0 could not be told
from.
- Added `BoardController.itemCount` (constant time) and `BoardController.keys`,
which count and list the items on the board, not counting those animating out.
- Fix: a key repeated inside one `setItems` call was refused with the message for
a key already on the board, which advised `updateItem`; it now says the key
appears more than once in the placements.
- `addItem`, `moveItem` and `setItems` now document that a span outside the grid
is kept, and shown once the grid covers it.
- `BoardController`'s internal members, the id-keyed reads, the drag and animation
channels, the render object's registration and the debug counters, moved to the
`BoardControllerInternals` extension, which the package does not export, so they
no longer appear beside the supported API. `BoardAnimationReader` is no longer
exported.
- The README has a `Board` section with a quick start, and every public board
config field and enum value is documented.
- `Board` passes `scrollCacheExtent`, `dragStartBehavior`,
`keyboardDismissBehavior` and `hitTestBehavior` through to its scroll view.
- `BoardDragConfig.dragStartDelay` sets the default handle's long press, and
`BoardDelayedDragHandle.delay` a delayed handle's; `resizeHandleExtent` sets how
deep the default resize strips reach.
- `BoardDragConfig.onDragStart`, `onDragTargetChanged` and `onDragEnd` report a
drag's lifecycle: its start and kind, each change of its drop target (for a live
label), and its end, committed or not. They are delivered after the board call
that caused them has returned, in a microtask or at the start of a pointer
release, and never inside a controller mutation, a build or the frame's
finalize, so a handler may mutate the board and call `setState`.
- A mouse over an item's resize strip shows a resize cursor, and a drag shows its
cursor, grabbing for a move and the resize cursor for a resize, until it ends.
- A range selection dragged to the edge of the board scrolls it and extends the
range as the cells arrive; `BoardSelectionConfig.autoScrollEdgeZone` and
`autoScrollMaxVelocity` tune it as the drag config's do.
- Assigning `BoardController.rows` or `columns` a new axis, to zoom for instance,
keeps the row or column at the leading edge of the scrolled area where it was,
instead of keeping the pixel offset and showing other rows.
- `BoardItemView.presence` hands an item builder the item's enter/exit ramp as
an `Animation<double>`: `forward` while it enters, `reverse` while it leaves,
`completed` at rest and `dismissed` once it has gone, so a `FadeTransition` or
any other transition can run with the board's own growth. Every build of one
item hands the same object. `BoardItemView`'s constructor takes it as a new
required argument.
- `Board.restorationId` restores the board's two scroll offsets after an app
restart, as a `ListView`'s `restorationId` does. `TwoDimensionalScrollView`
does not forward one to its scrollable, so the board's scroll view now builds
the scrollable itself.
- `BoardDragController` is no longer exported. `Board` builds its own and no
app could reach it; `BoardDragConfig`'s `onDragStart`, `onDragTargetChanged`
and `onDragEnd` are how an app follows a drag. `BoardDragKind` and
`BoardDropTarget`, which those callbacks carry, stay exported.
- `BoardController.animateTrackResize`, an internal-use channel, no longer
takes a target extent: it reads the one the axis stores. The internal-use
`BoardController.finalizeTrackResize` is removed.
- Added `BoardController.laneOrder`, a constructor parameter and a settable
property: a `Comparator` over items that orders the lanes of items whose
intervals along the sweep axis are identical in one lane-axis track, after
their start and their descending end and before the internal id that breaks
its ties. `hasLaneOrder` says whether one is set, through any reference. With
none, lanes resolve as before. Assigning another order re-sorts every occupied
lane bucket and fires one structural notification naming the keys whose lane
changed, an empty set when none did. Under an order, a payload write of a
laned item through `updateItem`, through `setItems` for a kept key, or by
re-adding a key while it exits re-sorts that item's bucket, and the items it
re-lanes slide. An `updateItem` whose re-sort moves a lane fires one
structural notification naming the keys it re-laned and no item-data
notification, in a `runBatch` or outside one. An order that throws is
reported through `FlutterError.reportError`, and that sort orders by id.
- Added `BoardController.cellAt` and `BoardController.itemAt`, which name the
cell and the topmost item painting under a global point, so an app's own
gestures over the board need not find its render object. Both answer null with
no board mounted on the controller and before its first layout.
- Added `BoardController.globalRectOfCell`, which gives the rect, in global
logical pixels, at which a cell paints, a frozen cell in its band. It answers
null with no board mounted on the controller, before its first layout and for
an index outside its axis. It maps the corners of the port's `rectOfCell`
through `BoardRenderPort.paintLocalToGlobal`, a new member of the port and the
inverse of `globalToPaintLocal`, which every implementation of the port gains.
- Fix: another scroll during a spring-back a resize's own make-room preview
started, a `jumpTo`, an `animateTo`, a mouse wheel, a second pointer or the
drag's autoscroller, read as part of that spring-back, which moves no resize
target, so the target under a still pointer moved by less than the content
scrolled, or not at all. Such a
scroll now moves that target by its whole scroll, as it does with no
spring-back running, while the spring-back itself still moves it by nothing;
and where that preview stands, the autoscroller steps from an overscroll by its
step instead of landing on the end of the scroll range. To tell the two apart,
a board's scroll positions now report the board's own scroll physics in
`ScrollPosition.physics`, installed outermost, wrapping the physics the app
gives in `Board.verticalDetails` and `Board.horizontalDetails`, and answering
every member as those do. A scroll position that an app's `ScrollController`
creates without the physics its `Scrollable` gives it does not carry the
board's physics, and there such a scroll still moves the target by less than
its scroll.
- Fix: a sticky header retiring by push-up painted above the tree sliver's own
paint origin with no clip, so it was drawn over whatever sat above the scroll
view: a tree short enough to fit its viewport declares no visual overflow, so
the viewport pushes no clip either. The header is now clipped to the sliver's
paint region at the top as it already was at the bottom, and the 0.0.35
no-clip fast path still applies to settled headers.
- Fix: when the tree removed rows after a frame, rows scrolled out of its cache
region or rows of removed nodes, it also built every other widget waiting to
rebuild. A widget outside the tree that an earlier post-frame callback had
called `setState` on threw "Tried to build dirty widget in the wrong build
scope" in debug builds, and then ignored its `setState` calls until its parent
rebuilt it; in release builds it was built inside the callback, outside a
frame. Removing rows now builds nothing, and that widget rebuilds in the next
frame.
- Fix: a row the tree dropped, one scrolled out of its cache region or one of a
removed node, stayed deactivated until the next frame, because the tree dropped
it after a frame had already disposed what it removed. A widget in that row
that listens to every pointer event until it is disposed, such as a `Tooltip`,
was still reached by the next pointer event, and in debug builds threw "Looking
up a deactivated widget's ancestor is unsafe", then "multiple tickers were
created". The tree now drops such rows at the end of the layout that leaves
them unretained, as Flutter's own slivers drop theirs, so the same frame
disposes them; a row still waits for a running enter, exit or extent animation
or FLIP slide before it goes. `TreeChildManager.removeChild`, which
`SliverTreeElement` left empty, now removes the row, and the render object
calls it inside its layout.
- Fix: an animated `TreeController.expand` or `expandAll` grew a row in from
zero height although the row was still on screen: one an animated `moveNode`
had put under the collapsed parent in the same frame, or one still sliding into
that parent, including a row directly above the parent that the parent's header
was absorbing. The row vanished, then regrew while it slid. `SyncedSliverTree`
and `SectionedSliverList` did this to every row one sync moved into a parent or
section that the same sync added, or that gained its first child, and then
expanded by `initiallyExpanded`, by the per-node or per-section initial
expansion, or by remembered expansion. Such a row now keeps its full height and
slides from where it was painted to its new place, as a row moved into an
expanded parent does; a row the parent's header was absorbing keeps emerging
from behind that header.
- Fix: in debug builds, expanding a large subtree while any slide ran reported
"Row ... paints at ... with no render box" for the entering rows below the ones
layout builds. Layout leaves those rows unbuilt on purpose while they sit on
screen at small extents, so that an expand does not mount its whole subtree in
one frame; the check now covers only the rows layout promises to build on
screen.
- Fix: rows shorter than the height the tree assumes for a row it has not
measured (`TreeController.defaultExtent`, 48 px) left part of the viewport
blank: the first layout of a tree of such rows, or a jump into rows not yet
measured, built only the rows that 48 px guesses filled, and the rest of the
viewport stayed empty until something else asked for a layout. A layout now
builds the rows its measurements bring on screen.
- Fix: a row that is not animating, below rows whose extents animate, stayed
unbuilt and blank while on screen when a scroll during the animation brought
it into view for the first time, as an animated `animateScrollToKey` through
an expanding ancestor does. Such a row is now built wherever the viewport
shows it; growing rows still mount within the expand's budget.
- Fix: when rows above the top of the viewport measured at a height other
than their estimate, the scroll correction that keeps the top row in place
was lost if the frame had already made its two corrections, or if a slide
animation was running, so the content stayed shifted for good. Such a
measurement now waits for a layout that can make its correction, and the top
row keeps its place throughout. A jump to `TreeController.scrollOffsetOf`
in between lands where it should. In the calendar, opening Agenda lost such
a correction of a few pixels, leaving the list that far from the row it had
jumped to, and the day list could leave blank rows at its bottom.
- Fix: in debug builds the check that reports a row painted on screen with
no render box ran only while a slide animation ran; it now runs on every
frame, sparing only rows whose extents animate.
- Fix: a move that revealed a row the tree had not measured, such as a sync
or an animated `TreeController.moveNode` taking a row out of a collapsed
parent, slid the rows below it from places off by the difference between the
row's height and the height the tree assumes for a row it has not measured
(`TreeController.defaultExtent`, 48 px): in the frame that applied the move,
those rows jumped by that difference. A row taller than a collapsed parent a
sync added above it and moved it into jumped the same way, and a row a sync
added after the move stood at its new place while the rows above it slid. The
layout that applies such a move now re-bases each slide on the heights it
measures, so every row starts where it stood, and a row added after the move
starts below the row it follows and slides with it.
- Fix: under `TreeAnimationStyle.disabled`, or any style that gives the move
no slide, a row that a sync or an animated
`TreeController.moveNode` (or a drag dropped into a collapsed parent) hid
under a collapsed parent kept its element mounted, and every later move
carried it on. It now loses its element in the frame that hides it, as an
instant collapse's rows do.
- Fix: a move that hid rows under a collapsed parent or revealed rows from
one, such as a sync, an animated `TreeController.moveNode` or a
`SectionedListController.moveItem` across a collapsed section, changed the
sliver's scroll extent in the frame that applied it, while its rows slid:
a hide cut the list short under the rows still sliding up into it, so the
slivers after it and the scroll position jumped, and a reveal grew it at
once. The extent now moves from its old value to its new one over the
slide's duration and curve, laying out on each frame meanwhile, and never
less than the lowest row the tree paints. A batch that joins or leaves no
row lays out as before. `TreeController.animateScrollToKey` issued while
such a move eases the extent, or right after one, lands on the settled
geometry.
- Fix: when a sync dropped a collapsed parent and moved the rows it hid
below a row above it, the dropped parent slid out of the space it stood in
while it shrank, and the rows it had hidden showed in strips of uneven
height, clipped against its moving box. The parent now shrinks inside the
space it stood in, and the rows it hid stay hidden until it begins to
shrink, then slide out from behind it. A sync that re-adds the parent
before its exit ends keeps it where it was painted, and its rows paint
whole from then on.
- Fix: a `SliverReorderableTree` drag preview, the default one, a
`dragProxyBuilder`'s and the clones of a dragged parent's descendants alike,
was built in the root `Overlay` without the themes of the page that holds
the tree, so a row reading `Theme.of` or `InputDecorationTheme.of` drew with
the app's values while dragged. The preview is now wrapped in the
`InheritedTheme`s found between the tree and that overlay when the drag
starts. `Material` is still not carried: a row built from Material widgets
needs a `dragProxyBuilder` that puts it back.
- Fix: a row that slid out of the viewport during a move, which the tree
paints from the viewport's edge, was painted without the rules every other
row follows. A row revealed from a collapsed parent toward a place past the
viewport's edge was drawn whole over that parent in the frame that applied
the move, and a dropped collapsed parent at the viewport's edge slid out of
the space it stood in at full height, drawn over by the rows it had hidden.
Such a row now stays hidden behind the parent it leaves until it slides out
from behind it, a dropped parent shrinks inside its space wherever it
stands, and a row whose extent animates is drawn at that extent.
- A tree that shares its `TreeController` with another no longer lays out on
every frame while only the other tree's extent eases after a move.
- Fix: a row that a move hid under a collapsed parent below the viewport was
painted twice while it slid out to the viewport's edge. When the parent was
built just below that edge, one copy started a tenth of the viewport above
the row's place; when the parent was itself sliding out of the viewport, the
row jumped in the frame that applied the move; and a parent that slid out
past the edge was painted twice. When the parent kept less than a pixel on
screen, the row slid toward the parent's place in the list instead of to
where the parent was drawn. Such a row is now painted once, starts where it
stood, and slides out to the edge, covered by its parent where the two meet.
- Fix: during a drag, a row whose slide out of the viewport had just ended,
and which the drag's make-room offset moved back onto the screen, was missed
by a tap there and placed lower than it was drawn by the drop-target lookup,
until the tree next laid out.
- Fix: when the list scrolled in the frame that applied a move, rows sliding
out to the viewport's edge did not start where they were drawn. A row that the
move took back out of a collapsed parent jumped by the scroll distance; with
any move in that frame, a row whose place the scroll brought on screen jumped
to the viewport's top edge, and one whose place the scroll carried past the
other edge disappeared; and a row that the move revealed from a collapsed
parent below the viewport appeared part of the way up the screen instead of
sliding in from below it. Each now starts where it is drawn, or below the
edge, and slides on from there.
- Fix: a row sliding out to the viewport's edge that a move brought back on
screen kept sliding out, was not drawn until that slide ended, and then
appeared at its new place. It now slides from where it is drawn to its new
place, and to its new indent when the move changes its depth.
- Fix: a row sliding out to the viewport's edge whose place a scroll brought on
screen aimed its slide back at a place estimated from rows the tree had not
yet measured. With no move in that frame, it jumped by the estimate's error;
and when its measured place was on screen while its estimated one was not,
with or without a move, it kept sliding out, disappeared, and appeared at its
place only when that slide ended. It now slides from where it is drawn to its
measured place.
- Fix: when a move gave a row it kept visible a new height, such as the moved
row itself, the tree's scroll extent, and whatever follows the tree, did not
move with the rows sliding below it. Depending on where the row went and
whether it grew or shrank, the extent held its old value until the slide
ended and then jumped, jumped at once by part or all of the change, dipped
below both its old and its new value, or bounced. It now moves from its old
value to its new one on the slide's curve, in each tree that shares the
controller, and never cuts off a row where it is drawn.
- Fix: a move made between frames, such as a `moveNode` call from a tap
handler, restarted the slide of each row that was mid-slide, rows it did not
move included: each held its place for a frame, then started again from rest
and arrived late. A row whose slide ended in the frame that applied the move
crept back over its last few pixels for a whole slide. A row the move leaves
where it is now slides on undisturbed, and a row it moves starts from where
its slide has brought it.
- Fix: a move that changed one direction of a sliding row, such as a sync that
put a row sliding down one level deeper at the same height, restarted its
slide in both directions, so the direction the move left alone stopped,
started again from rest and arrived late. Each direction of a slide now runs
on its own clock, and a move restarts only the direction it changes.
- Fix: a row sliding out to the viewport's edge that a move put a level
deeper, its new place still off screen, jumped to its new indent in one
frame. It now slides into its indent on its way out, and its slide ends when
it leaves the screen, as it would without the move.
- Fix: a row sliding in from below the viewport's edge, still drawn below
it, restarted its slide from just inside the edge when a sync or a move
changed only other rows or only its indent, so it trailed its path and
arrived late; and a row a scroll left sliding out past the viewport's edge,
still drawn on screen, was turned back to stop at the edge when a sync or a
move changed only other rows. A row whose top the sync or move leaves where
it is now slides on as it was, and slides into a new indent on the way.
- Fix: a move made between frames, such as from a tap handler, while rows
above other rows animated their height (an expand or collapse, an
expandAll, an insert or a removal), held the rows below them for a frame,
so they trailed the animation and arrived late, as did the rows below a row
whose height a remove or an insert made after the move, in the same gap
between frames, started or reversed while another such animation ran. A
row the move leaves where it is now keeps to the animation's course,
whatever order the calls are made in.
- Fix: a move made between frames, such as from a timer or a stream
listener, while a drag's make-room gap was still opening, closing or moving,
held the rows the gap moves for a frame, so they trailed the gap and arrived
late. They now keep to the gap's course. A drop made while a row was still
sliding from an earlier move no longer makes that row jump by the gap's
offset: it starts where it was drawn.
- Fix: during an animated `expandAll`, the rows below the rows it shows
were placed as if those rows were `TreeController.defaultExtent` tall
whenever they measured another height, so they overshot and jumped back
when the animation ended, and the sliver's extent did the same. They now
follow the measured heights on every frame, in every tree on the
controller.
- **BREAKING** Removed `SlideAnimation` from the exports. No API of the
package handed one out; the slide engine keeps each slide's state to itself.
- Added `TreeController.getMeasuredExtentNid`, `getMeasuredExtent` by node id,
for the package's own render layer.
- Added `CalendarSchedule`, the schedule a form edits for any kind of entry:
its civil days and wall minutes, its length kept by a new start time and both
wall times by a new start day, all-day turned on and back, and its times on a
zone's clock, null where the clock skips one; and `CalendarScheduleCheck`,
which names, as `CalendarScheduleProblem`s, which of the edit rules' and the
policy's answers refuse a schedule, lists the entries it overlaps, gives the
first minute its start may take and the next free range of its length, under a
kind's `CalendarScheduleOptions`. `CalendarEditRules.firstSlot` takes an
optional `lengthMinutes`, the length of the range it finds, still stepping by
the slot.
- Added `CalendarScheduleCheck.timesChecked`, whether a schedule's end is
after its start and the clock reads both its times, so that its problems
hold every rule's answer, and `CalendarScheduleCheck.withSchedule`, the
check of another schedule under the same rules, time, entry, others and
options.
- Added `CalendarTimePicker.subject`, what the picker edits: a new subject
ends every hold, user motion and typed digit without a report and moves
the columns to the value over the theme's motion, so one picker can serve
several fields.
- Removed `CalendarScheduleOptions.lengthChoices` and
`CalendarScheduleOptions.defaultLengthChoices`, with the constructor's
`lengthChoices` parameter: the options hold `allowsAllDay` and `spansDays`
alone, the constructor is `const`, and `CalendarScheduleOptions.standard`
is a `static const`.
- Added `CalendarDayPicker`, an inline picker of a day on the calendar
card of Agenda and Day: folded into its week row on the value's week,
unfolding into the month, under the month's title, which opens the month
picker, and chevrons that step a week, a month or a year; a tap on a day
reports it through `onChanged`. Its chevrons, swipes and month picks only
move the card unless `headerSelects`, which makes a folded chevron step
and a month pick select a day as Agenda's do; its strips scroll as
Agenda's. A day before `firstDay` or after `lastDay`, or one `isEnabled`
refuses, draws disabled and takes no tap; `isEnabled` is asked of a day as
its cell first builds, at most once per predicate and value. It reads
its days on the clock of `store`'s zone and asks `store` to read the
month it shows; its weeks start on `firstColumn`
and show all seven weekdays. With `daysToEdges` it pads no side and
spreads its columns so that the circles of the first and last columns
reach its sides, lining its days up with the fields above and below it.
With `browsesBeforeFirstDay` false it browses to no week, month or year
before those of `firstDay`, or of the value where that is earlier: its week
row and month stop there whether a chevron, a swipe or a fold moves them,
its previous chevron draws disabled there, and its month picker draws the
months before that month disabled and takes no tap on them. It opens on
`initialView`, a `CalendarDayPickerView` of whether it is folded and
whether its month picker shows, by default folded with the month picker
closed, and reports the view each fold, unfold, and opening or closing of
the month picker turns it to through `onViewChanged`, so a host can open
its next picker on the view its last one showed.
- Added `CalendarScheduleCheck.firstStartDay`, the first day a new start
may lie on as the policy's earliest starts of yesterday and today say, and
`CalendarScheduleCheck.endDays`, the days the schedule's end may lie on:
from its start day, or for a fixed start the first day whose 24:00 the
policy admits as its end, to the start day where the options take no
spanning days, or the last day the day limit covers.
- Changed `CalendarTimePicker` to draw no box of its own: it no longer
fills a rounded box in the theme's `surface` with an `outline` border, and
its columns, pills and footer lie on whatever surface is behind it, inside
its 8-pixel padding. Its columns still fade their top and bottom rows into
the theme's `surface`, so it lies on a surface of that colour. A host that
wants the box draws it around the picker.
- Added `CalendarDayPicker.headerTrailing`, a widget at the end of the day
picker's header row, after its chevrons, centred on the row, folded,
unfolded and over the month picker.
- Added `CalendarDateTimePicker`, an inline picker of a day and a time of
it, whose two views take turns: its date view, a `CalendarDayPicker`, and
its time view, a header naming the day over a `CalendarTimePicker`, on a
card as the day picker's. A view control at the end of each view's
header, at the same place in both, switches between them: a stadium track
filled with the theme's `background`, whose Date and Time segments share
its width, and a pill in its `primaryTint` under the shown view's segment,
whose label is in its `primary` and the other's in its `textSecondary`; a
screen reader hears the segments as buttons in a mutually exclusive group.
The control takes at most half its header row, scaling down where its
labels would take more.
The picker opens on its date view, or on its time view where
`initialShowsTime` says, and turns only as a segment is tapped, a day
picked keeping the date view; each turn reports through
`onShowsTimeChanged`. Over the theme's motion the picker's height
moves between the views' heights, the view turned to lying at full
opacity under the one left, which fades out, as the pill slides to the new
segment; the date view keeps its state, its fold and browse included,
while the time view shows. A tap on a day reports it through `onChanged`
with the time, or, where the new day does not offer that time, with the
offered time of the day nearest it on `minuteStep`; a pick of a time
reports it with the day. The time picker offers the times `timeBoundsOf`
and `isTimeEnabled` give for the day that the clock of the store's zone
reads; `isTimeEnabled` is asked of each time of the day at most once while
the day, the predicate and the zone stay. With a null `minute` it picks a day alone, showing its date view with
no control; a `minute` that turns null turns it to its date view, the time
view keeping the times it offered, asking `timeBoundsOf` and
`isTimeEnabled` nothing more. Added
`CalendarLocalizations.dateTimePickerDateLabel` and
`dateTimePickerTimeLabel`, the segments' labels.
- Fix: over a store with no zone, a `CalendarView.clock` reading a
`TZDateTime` marked as today, and opened on, the date package timezone's
`local` location reads, UTC unless an app sets it, and gave the views that
`TZDateTime` as the current time. The calendar now takes such a reading as
the device's local time, the same instant, as it takes any reading with no
zone.
- Fix: `create` held a draft whose id names a stored entry, and that keeps
that entry's times and kind, to no hours: a `CachingCalendarStore` sent
such a draft outside its `hours` to its data source, and a
`MemoryCalendarStore` failed it with an `ArgumentError` for its id. On both
stores a draft outside the hours now fails with a `CalendarHoursException`,
whatever its id, a `MemoryCalendarStore` checking the hours before the id;
`update` and `requestMove` still take an entry that keeps its stored times
outside the hours.
- Fix: in Week and Day under a `dayLimit`, an end handle released over a
later day, or a bar's day edge released past the limit, of an entry already
longer than the limit was held at the range the limit admits, which ends
before the entry does, or for a bar's leading edge starts after it, so a
drag that lengthened the entry wrote a shorter one. Such a release now
requests nothing.
- Fix: `CalendarSchedule` kept no pass of a repeated stretch, the wall time a
clock turned back reads twice, and measured its length in wall minutes.
`CalendarSchedule.of` kept each edge's wall minute alone and
`CalendarSchedule.timesOn` gave the earlier instant of a time read twice, so
the schedule of an entry from 01:30 EST to 03:00 EST on New York's 2026-11-01
started at 01:30 EDT, an hour early. `CalendarSchedule.of` now keeps the clock
its start was read on and the pass each edge lies in: a start in the later
pass, and an end in the first pass, the later one or neither, an end its clock
reads once holding the start's later pass, or none. An end at the instant a
clock goes back reads as the stretch's end in the first pass, so
`CalendarSchedule.endMinute` stays from 1 to 1440: an end at Havana's later
00:00 of 2026-11-01 reads 01:00, where it read minute 0.
`CalendarSchedule.timesOn` applies each pass on the clock it is asked, so on
the schedule's clock it gives back the instants the schedule was read from,
and ends an end holding no pass as `CalendarDates.rangeEndAtWallMinute` ends a
range from the start, as Week's create does: a schedule from 01:30 to 02:00
moved onto New York's 2026-11-01 lasts 30 minutes from the first 01:30, where
it lasted 90. `CalendarSchedule.lengthMinutes` is the elapsed minutes between
the schedule's instants on its clock, and its wall minutes where that clock
skips an edge: on New York's clock, 55 for 01:15 EDT to 01:10 EST of
2026-11-01, where it was -5, 210 for 00:30 EDT to 03:00 EST that day, where it
was 150, and 120 for 01:00 EST to 04:00 EDT of 2027-03-14, where it was 180.
`CalendarSchedule.withStartMinute` and `CalendarSchedule.withLength` keep that
length, the end at the new start's instant plus it, in the pass that instant
reads, or that many wall minutes after a start the clock skips;
`CalendarSchedule.withStartDay` keeps both wall times, as before, and the
passes and the clock, a pass having an effect only on a day whose clock reads
its edge's time twice; and `CalendarSchedule.withEndDay`,
`CalendarSchedule.withEndMinute` and `CalendarSchedule.withAllDay` keep the
passes and the clock. `CalendarSchedule.startMinute` and
`CalendarSchedule.endMinute` are getters where they were fields, read the
same. A length ending before 1970 now ends on the day it runs to: 10:00 to
11:00 of 1969-12-31 with `withLength(60)` ended at minute -780 of 1970-01-01.
`CalendarSchedule.==` and `CalendarSchedule.hashCode` compare the days, the
kind, the timed minutes, now held once, the passes and the clock, so two timed
schedules of the same days, minutes, passes and clock compare equal however
they were reached, where a new start or end minute left a stale copy of the
timed minutes that made them unequal. `CalendarSchedule.toString` marks a
later start, a later end and a first-pass end.
- Fix: `CalendarScheduleCheck` compared wall minutes where a clock reads a
stretch twice. `CalendarScheduleCheck.problems` reported
`CalendarScheduleBeforeEarliest` from the start's wall minute, so with now in
the later pass a new start in the first pass, before now, was admitted, such
as 01:50 EDT at 01:45 EST on New York's 2026-11-01 under a `HistoryLockPolicy`
that locks earlier today; it now reports it where the start's instant on now's
clock is before the policy's earliest start.
`CalendarScheduleCheck.timesChecked` and the
`CalendarScheduleEndNotAfterStart` of `CalendarScheduleCheck.problems` tell
whether the end is after the start from its instants on now's clock where that
clock reads both times, and from `CalendarSchedule.lengthMinutes` only where
it skips one. `CalendarScheduleCheck.nextFree` keeps the passes of the range
it finds, searches from the later instant of the schedule's start and the
earliest start, in that one's pass, so a schedule starting in a later pass no
longer gets a range an hour before it, and finds a range of the schedule's
length in elapsed minutes, so a schedule across the instant a clock goes back
fits a gap as long as it lasts. `CalendarScheduleCheck.firstStartMinute` keeps
its value, the first wall minute in the earliest start's occurrence.
- Added `occurrence` and `elapsedMinutes`, optional named parameters of
`CalendarEditRules.firstSlot`. With `occurrence`, the search reads the day's
clock in that instant's occurrence, and its slots start no earlier than the
first wall minute in that occurrence not before the earliest start, rounded up
to the slot grid; without it the search reads the day's clock as before, in
`CalendarEarliestStart.occurrence`, the occurrence `firstSlot` reads where its
caller names none. With `elapsedMinutes`, a slot lasts that many minutes of
elapsed time, its end its start plus them, in place of `lengthMinutes`' wall
minutes, and fits by `until` where its wall span ends by it, so a slot across
the instant a clock goes back or skips ahead lasts its length too. `firstSlot`
throws an `ArgumentError` for an `elapsedMinutes` under 1 or given beside a
`lengthMinutes`.
- Fix: on a day whose clock skips its midnight, Agenda listed an entry
carried from the day before from 00:00, a time that day's clock never
reads, where it lists one from the day's start from 01:00; and Month's
hours split counted such a part inside hours that end before the day's
first time, so under 00:00-00:30 an entry on America/Havana's clock from
2026-03-07 23:50 to 2026-03-08 01:20 had a chip. Both now start the part at
the minute the day's clock starts at.
- Fix: `CalendarDates.isLaterOccurrence` answered true for a plain UTC
`DateTime` wherever the device's offset is not zero, reading its UTC fields
as a wall time on the device's clock. A plain UTC `DateTime` names no clock
the calendar reads, the device's or a zone's, so each helper that reads the
clock a time chooses now throws an `ArgumentError` naming it:
`CalendarDates.isLaterOccurrence`, `isDayStart`, `clockGoesBackOn`,
`firstWallMinuteNotBefore`, `lastWallMinuteNotAfter` and
`rangeEndAtWallMinute`'s start, `CalendarSchedule.of`,
`CalendarDayHours.holdsTimes` of a timed range, and `CalendarAvailability`'s
`rangesOn` and, where it names no zone, `holds`; an availability naming a
zone reads any time's instant on that zone's clock. `CalendarNow` still
takes a UTC time as its local time. On the device's clock, `CalendarDates.timeAtWallMinute`,
`endAtWallMinute`, `rangeEndAtWallMinute`, `firstWallMinuteNotBefore` and
`lastWallMinuteNotAfter` read a plain UTC `from` by its UTC fields, so in a
stretch the clock repeats they could pick the other occurrence; they now
read it as its instant on the device's clock, as their documents say.
- Fix: `CalendarDateTimePicker` reported a pick of a time with its `day` as
the host gave it, a time past midnight included, where `onChanged` promises
the start of that date on the clock of the store's zone, as a tap on a day
reports it. A pick of a time now reports that day start.
- The calendar's composition layer (`CalendarView`, its header, the
calendar card, the day and date-time pickers, the zone panel and
`CalendarThemeExtension`) builds on `package:material_ui`, which Flutter
names in place of `package:flutter/material.dart` from 3.47, and the
package depends on `material_ui`. Its `Theme`, `Material` and
`MaterialLocalizations` are types apart from the legacy library's, so the
calendar reads an app's Material theme, and its view menu the
`MaterialLocalizations` it needs, only from an app built on `material_ui`.
- Fix: in an app that gives no `MaterialLocalizations` of `material_ui`, as
one still on `package:flutter/material.dart` gives none, a `CalendarView`
listing more than one view threw at its first build, and so did
`CalendarZonePanel`'s search field; the field's text menu threw there too,
and on iOS and macOS for want of `cupertino_ui`'s `CupertinoLocalizations`.
Where the app gives none of them, the calendar and the panel now put in
the US English ones a `material_ui` `MaterialApp` gives by default, in any
locale and keeping the app's text direction, and the package depends on
`cupertino_ui`, on which `material_ui` depends. Such an app, whose theme
the calendar cannot read, gives the calendar its theme through a
`CalendarTheme`.
- Fix: `CachingCalendarStore` could keep a read's out-of-date answer of an
entry that had a write in flight. Where a read sent or a change announced
since the write had contradicted the write's answer, or the answer changed
nothing because a read sent since agreed with it, a later read sent before
the answer that answered after it was stored as it came, with no read
again: an entry another client had moved showed on its old day, or one the
write put back was lost, while the status was ready. The store now keeps
what it holds and reads the days of both again, as for such a read that
answers first.
- Fix: once a newer read found an entry gone, `CachingCalendarStore`
forgot what a write's answer, an announced change or a read sent since an
older read had told it of that entry, so the older read's answer, arriving
later, was stored as current: an entry another client had moved or deleted
showed on its old day while the status was ready, and nothing was read
again. Such an answer is now superseded as it was before the entry was
forgotten, one that contradicts a write's answer has its days read again,
and a write's answer arriving after the entry was forgotten is checked
against those changes too.
- Perf: `CachingCalendarStore` stepped through every day of an entry to file
it under the few days it had read, so storing, moving or forgetting an entry
that runs for millions of days, such as one ending on 31 December 9999, cost
millions of lookups on the UI isolate each time; so did a read of the
entries, or of those booked on a set of resources, over a range that long,
and a zone change over read days far apart. Each such walk now steps
through the days only where they are no more than the days it reads, and
otherwise reads those days, so it costs at most them.
- Fix: `CalendarEditRules.firstSlot` searched from a `from` before the
hours' start and up to an `until` after their end, so
`CalendarScheduleCheck.nextFree` of a stored entry kept before the hours
offered a range outside them, which the same check then refused as
`CalendarScheduleOutsideHours`. A first slot now always lies in the
hours.
- Fix: in Week and Day, a store change that gave the all-day strip another
number of rows cancelled a block's move or resize in flight, and one that
stacked a bar before a bar being moved or resized cancelled that bar's,
so the release requested nothing. The strip now keeps its rows under a
block's drag until it requests its landing or ends, and a dragged bar
keeps its row, the other bars stacking around it.
- Fix: given another store, Agenda's day list, the week strip and the
month strip asked it to read none of the days they showed, so a day past
the store's shown range stayed loading until a scroll. Each now reads the
days it shows from the new store, after the frame that gives it.
- Fix: the header's view menu drew its names in the Material theme's text
colour on the calendar theme's surface, so a dark calendar theme in a
light app, or the default `CalendarThemeExtension` in a dark app, drew
them nearly invisible. They now draw in the calendar theme's text colour,
as the menu's icons do.
- Fix: under a right-to-left `Directionality`, Month's weekday letters ran
right to left over a board whose columns run left to right, so Monday's
letter sat over Sunday's column, and a board that scrolled across started
its letters at the wrong edge. The letters now run left to right, as the
columns under them do.
- Fix: Month's arrow keys moved the board's selection by cell, held at the
grid's edges: no key left the first cell of a month that starts on the
grid's first weekday, so Monday to Friday a month starting on a weekend
had no key to the month before, and a key past a row's end did nothing.
Left and Right now step to the shown day before or after on the screen,
and Up and Down to the day a week before or after, into the next row and
the next or previous month. A day the grid shows is selected and scrolled
into view at once, as the board's own keys do, and a day of another month
once that month shows.
- Fix: at a large text size, or under the platform's line height override,
the days' labels did not fit their fixed boxes. Week's day header, 40 px
tall, cut off each day's number and overflowed. The weekday names in the
week strip and in the folded day and date-time pickers wrapped and
overflowed their days. The day numbers in their circles, Month's day
numbers, and the weekday letters and names heading Month and the calendar
card were cut off. Week's day header now grows to hold its names and
numbers, and the week strip's days to hold their tallest weekday name,
each as its text lays out at the text size and line height override.
Each weekday name and day number keeps to one line and, where its day
cannot hold it, scales down; every label of a kind in a row scales alike,
so a row's names keep one size and line up, as do its numbers. Today's
ring and the selected day's pill grow with the number, keep the room they
leave around it, and stay round at each end.
- Fix: a board whose tracks filled its viewport could still scroll by a
rounding residue. Tracks sized to share the viewport's extent can sum to a
hair past it in doubles (96 rows of 1636 / 96 px come to 1.8e-12 px past
1636 px), which the board gave its scroll position as the scroll range, so
the axis's scrollable took drags with nothing to scroll. Where an axis's
tracks pass the viewport by no more than `precisionErrorTolerance`, the
board now gives it no scroll range.
- Week's and Day's all-day strip stands apart from the hours. Its rows are
24 px tall, with each bar and "+N more" chip 2 px inside its row's top and
bottom, so the bars of neighbouring rows lie 4 px apart rather than 2 px,
and a tap in a bar's row above or below the bar opens the bar. A rule runs
along the bottom of the strip's last row across every day, though not the
hour gutter. A theme can have the strip cast a shadow from that edge onto
the hours and onto any of its own rows scrolling under it: the new
`CalendarThemeData.allDayStripShadows`, which is empty in the built-in
theme and so in `CalendarThemeExtension.fromColorScheme`'s, which gives
each built-in shadow in the scheme's `shadow` colour. A block lifted
across the edge paints over the shadow.
- Fix: in Week and Day, a bar's day-edge resize held at the day limit
requested the range it was held at when let go, though the clock had
since passed a time after which the edit policy refused that range or that
edge, as `HistoryLockPolicy` does at midnight. Its release now asks the policy
again, as a release over another day's cell does, and requests nothing
where it refuses; at the new minute the strip's marks and the landing label
drop the range it refuses. Let go in the frame in which
the store moved the bar's other edge, it requested that edge back; it now
requests nothing.
- Fix: in Week and Day, a drag held still while the clock passed a time
after which the edit policy refused its landing, as `lockEarlierToday`
refuses a time once it is past, kept showing that landing, which the
release then refused: a bar's move, over a day or into the slots, and a
block's under a policy that allows overlaps. A new minute now asks the
drop gate again for every drag, as a reload does, so the landing label
shows that nothing lands there.
- Added to `CalendarEditRules.firstSlot` `throughSecondPass`, which reads a
stretch the day's clock repeats in time order, its second pass once the
first pass's slots are done and before the time after it, and `admits`,
which passes over a slot it refuses.
- Added `CalendarDates.clockGoesBackOn`, the instant the second pass starts of
the stretch a day's clock reads twice (`repeatedStretchOf`): the instant the
clock goes back, or, on the later of two days a clock going back across
midnight repeats parts of, the instant it reads the day's 00:00 again; null
where the day's clock reads each time of the day once. It reads the clock of
a `TZDateTime` day's zone, and the device's otherwise.
- Fix: `CalendarScheduleCheck.nextFree`, from a time before a stretch the
clock repeats or in its first pass, never offered the stretch's second pass:
in New York on 2026-11-01, with 00:00 EDT to 01:00 EST and 02:00 EST to
04:00 EST taken, a schedule at 00:30 EDT got 04:00 EST, not the free
01:00 EST, and in Santiago on 2026-04-04, in hours of 23:00 to 24:00 whose
first pass was taken, it got none. Month's long press made its create the
same way. Both now read the second pass after the first, also from a time
in the first pass after its last slot.
- Fix: `CalendarScheduleCheck.nextFree` of a stored entry offered a range
the same check refused, as for an entry whose start the policy keeps; it
now offers only a range the policy lets the entry take
(`CalendarEditPolicy.admitsChange`).
- Fix: `CalendarScheduleCheck.nextFree`, under a policy that lets some
overlaps be, offered a range sharing time with another entry where the day
had no free range; it now offers none there, as its doc says.
- Fix: Agenda's time column was 64 px wide at any text size, so at larger
sizes an item's start lost its end, as "10:45 AM" did in Roboto at a text
scale of 1.3, and a gap row, 24 px tall, cut its time to that height, as at
a text scale of 2. The column is now as wide as the widest time it shows,
and the all-day label, at the text size and in the fonts loaded, and at
most half of a row's content, in which a time scales down rather than
losing its end; a gap row is as tall as its time.
- Fix: a policy's earliest start (`CalendarEditPolicy.earliestStartOn`) given
as a `TZDateTime` of another zone than the day's was read on that zone's
clock. On New York's 2026-04-21, 21:00 EDT given as its UTC time closed the
day, and 09:00 EDT given as 13:00Z made `CalendarEditRules.firstSlot`,
`CalendarScheduleCheck.firstStartMinute` and its `nextFree` start at
13:00 EDT, while the same check's problems read the instant right.
`CalendarEarliestStart` now holds its earliest as the same instant on its
day's clock, whatever clock it is given on, and keeps its day as given,
where it read a plain day beside a `TZDateTime` earliest as the day start of
the earliest's zone; `CalendarEditRules.earliestStartOn` still reads a plain
day as the day start of a zoned `now`'s zone before it asks the policy.
- Fix: where a clock goes back across midnight, `CalendarDates.repeatedStretchOf`
and `CalendarDates.clockGoesBackOn` gave the repeated stretch to the later
day: St. John's clock, going back from 00:01 NDT on 2010-11-07 to 23:01 NST
of Nov 6, gave Nov 6 no stretch and Nov 7 one of 60 minutes. So
`CalendarEditRules.firstSlot` with `throughSecondPass` found no slot on Nov 6
once its first pass was taken, Agenda left out the gap rows of Nov 6's second
pass and gave Nov 7 gap rows out of time order, and Week and Day, under a
policy that forbids overlaps, let a hold on a slot of Nov 6's stretch create
a range sharing time with an entry drawn on another row. Each day now has
its own part: Nov 6 reads 23:01 to 24:00 twice, 59 minutes, its second pass
from 02:31Z, and Nov 7 reads 00:00 to 00:01 twice, 1 minute, its second pass
from 03:30Z, when its clock reads 00:00 again. Of the 15,040 offset falls of
1970 to 2037 in the zone data, 87 cross midnight.
- Fix: `CalendarDates.endAtWallMinute` and `rangeEndAtWallMinute` read a
day's 24:00, which a clock going back across midnight reads in each pass of
the day before's stretch, at its first reading even from a time in the
second pass: on St. John's 2010-11-06 the 24:00 end of a range from
23:45 NST was 02:30Z, before the range's start, and `lastWallMinuteNotAfter`
of 23:59 NST from 23:45 NST gave 24:00. A `from` in that second pass now
reads the later 24:00, 03:30Z.
- Fix: a `CachingCalendarStore` day already read, then taken to have changed
by `invalidate`, an announced change, an error on the change stream, a
contradicted write or a zone change, stayed ready when its read again
failed: the shown range kept showing what the source may no longer hold,
with `readFailed` false and no `loadError`. Such a failure now marks the
day `readFailed`, still answering its entries, so the range is failed with
the read's error as `loadError`. Month, Week and Day show their failure
cover, Agenda shows the day's failed row in place of its items, and `show`,
`retry` and `refresh` read the day again. The read a `refresh` waits on
still marks only unread days, its failure failing the refresh.
- Fix: `show` with a last day before its first made that range the shown
one, ready with nothing read, and a later `refresh` or zone change asked
the data source for the reversed range. Both stores' `show` now throws an
`ArgumentError` naming `last`, in every build, as `CalendarDaysChanged`
does.
- Fix: with no Flutter binding, as in a plain Dart test, a store listener's
throw escaped the call that notified. A `MemoryCalendarStore` write threw
after applying its change, without calling `onChanged` or the later
listeners, and `CachingCalendarStore.requestMove` threw after sending, so
its caller got no future while the entry stayed pending. A store now
reports a listener's throw through `FlutterError.reportError`, whatever
`Listenable.onError` does, and notifies its other listeners.
- `CalendarDataSource` now documents which read errors reach `loadError`;
`CalendarSourceChange` documents that the end of a change stream means the
source announces nothing more, which a `CachingCalendarStore` takes as
silence, keeping what it holds; and `CachingCalendarStore.loadError`
documents the `ArgumentError` of a read answering a time the store's zone
cannot represent.
- Fix: in Week and Day, the all-day strip's rows were 24 px tall at any text
size, so from a text scale of 1.5 in Roboto a bar's title lost the bottom of
its line, the Less pill cut its word and the "+N more" chip scaled its text
down. A row is now as tall as a line of the theme's `chipTitleStyle`,
`monthMoreStyle` and `badgeStyle` needs at the text scale, with the room it
leaves around that line at no scaling, and still 24 px at none; a theme or
text scale given while the grid is up lays the rows out again. Month's lanes
grow the same way, where from a text scale of 1.3 a chip cut its title and a
card's times overflowed it: a chip lane, 18 px at no scaling, holds a line
of `chipTitleStyle` and `monthMoreStyle`, and a card lane, 36 px, a line of
`monthCardTitleStyle` over one of `monthCardTimeStyle`, so under `fitScreen`
a week holds fewer lanes at a larger text.
- Fix: in Week and Day, a drag let go in the call in which a store change
moved the dragged item, which ends the board's drag, still requested its
landing: a bar's day-edge resize held at the day limit requested the range
it was held at, and a block's move let go over a strip cell requested that
day as all-day. It now requests nothing.
- Fix: in Week and Day, a tap on a "+N more" chip with a second finger while
a block's move or resize ran showed four rows of bars and no count, leaving
a day's other bars neither shown nor counted, and the Less pill on a strip
still collapsed; a tap on the Less pill showed three bars and a count, and
no pill, in a strip still holding every row. The strip now shows and counts
its bars as the rows it keeps hold them, and the tap takes effect when the
drag requests its landing or ends.
- Fix: under a right-to-left `Directionality`, the "+N more" chip of Week's
and Day's all-day strip and the default bar's title, in Month too, lay
against the left while the rows counting entries outside the hours put their
count at the right. All three now lie against the start in the reading
direction, the title beside the bar's colour band; the day columns still
run left to right.
- Fix: the views measured a label again on each rebuild at the device's own
text scale of 1, as a day cell's number box does and the all-day strip's
rows and Month's lanes now do: their size cache took the device's scaler
and an unscaled one, which lay text out alike, as two keys that evicted
each other. It now takes them as one.
- Fix: in Month at a week scale that leaves some weeks out of view, a new
selected day of the shown month left the board where it was, so at a week
scale of 3 with April 28 selected, Today selected April 1 and the board
stayed on the month's last weeks. The board now scrolls the least that
shows a new selected day whole, after the frame that selects it and again
once its days are read where they are not; a board that shows the day
whole does not move, and none moves while two fingers hold it or a drag or
its fling scrolls it.
- Fix: under right to left, Agenda's times touched their cards, a gap row's
time did not line up with an item's, and the marker of the current time
drew its pill against the list's right edge, 8 px from its line, with the
line's dot at the list's left end. A row now mirrors whole: a time ends
8 px short of its card on the card's side, a gap row's time lines up with
an item's, and the marker's pill sits 8 px in from the right edge with its
line and dot starting at it.
- Fix: a screen reader never heard "today" on today's cell in the week
strip, the month strip or `CalendarDayPicker`, as it does in Month; the
label now ends with `CalendarLocalizations.today`, as "Tuesday, April 21,
has items, today".
- Fix: the month picker cut the names of other months where
`CalendarThemeData.monthNameStyle` was wider than `monthNameMarkedStyle`,
as "January" at 64 of its 72.4 px at 22 px against 15 px in a picker 240 px
wide: it scaled every name by the widest in the marked style alone. It now
scales them by the widest in either style, which it measures once per
style and text scale rather than at every build.
- Fix: `CalendarDateTimePicker` threw as the content of an `AlertDialog`, or
of any parent that asks its intrinsic size, and under an unbounded width, as
in a `Row`, because it built its header row under a `LayoutBuilder`. It now
lays out there as wide as its views' header rows and time picker need, its
control within half its row and its labels unscaled, and as tall as the
view it shows. `CalendarDayPicker.headerTrailing` now lies at its own width,
at most the header row's, and a `Flexible` or an `Expanded` one still shares
the row with the chevrons and the title by its flex.
- Fix: a tap on the selected day of `CalendarDayPicker` or
`CalendarDateTimePicker` reported nothing; it now reports the day through
`onChanged`, as a tap on any other day does. Under `headerSelects`, a pick
of the selected day's own month still reports nothing.
- Fix: with a null `value`, each column of `CalendarTimePicker` offered a
screen reader an increase but no decrease; it now offers both, either
picking the row the column rests on, as Up and Down do.
- Fix: `CalendarDayPicker` under a parent that asks its intrinsic height,
such as an `IntrinsicHeight`, answered less than the height it lays out at
and overflowed, folded into its week row, unfolded and with its month
picker open. It now answers the height it lays out at in each view and as
it moves between them: as a swipe slides its month, as it folds, and as its
month picker comes in or slides a year, with `daysToEdges` too. Every row
of the month picker is now as tall as a month whose name is the tallest in
either month name style, so the picker is as tall whichever months it
marks; this differs from before only where a theme's `monthNameStyle` and
`monthNameMarkedStyle` lay a name out at different heights, taller than a
day's circle.
- Fix: `CalendarView` given both a policy whose day limit is under 1 and a
negative `bottomPadding` threw the padding's `ArgumentError`, though its doc
names the policy's first; it now throws the policy's.
- `CalendarThemeData.disabledOpacity` now lists every reader, adding the
name of a month the day picker's month picker takes no tap on and the
built-in header's previous chevron while it steps back no further; and the
docs of `chipTitleStyle`, `monthMoreStyle`, `badgeStyle`,
`monthCardTitleStyle` and `monthCardTimeStyle` say that a line of each sets
how tall the all-day strip's rows and Month's lanes grow at a larger text.
- `CalendarEditPolicy.refusalsOf` asks a policy about a change of a stored
entry, a `CalendarChange` of the entry as stored and the start, end and kind
the change requests, and answers the `CalendarScheduleProblem`s that refuse
it, of the module's subclasses or the host's own, empty where it admits it.
`admitsChange` now takes a `CalendarChange` and a `CalendarNow`, answers
whether `refusalsOf` answers none, and is not to be overridden: a host
policy that overrides it with its old parameters no longer compiles, one
that overrides it with the new ones draws an analyzer warning and is asked
by no view, rule or check, and a policy limits changes by overriding
`refusalsOf`. `CalendarEditPolicy.all` answers the refusals of the first of
its policies that refuses, so over two history locks with the weaker first
the check reports the weaker lock's problems for a change both refuse, which
may differ from those it reported, while the same changes are refused.
`HistoryLockPolicy` gives its problems itself, so the check reports for it
what it reported before. `CalendarScheduleCheck` no longer derives a stored
entry's reasons from a policy's `mayEdit`, `mayMove`, `resizableEdges` and
`earliestStartOn`: it reports the policy's refusals as it gives them, and
`CalendarScheduleRefused` only where a policy gives it, beside any problem
the rules find.
- `CalendarStoreException` and `CalendarSourceChange` are `abstract base`
rather than `sealed`, so a host declares its own subclasses, and a `switch`
over either needs a default case. A `CachingCalendarStore` takes a change of
a kind it does not know as a `CalendarAllChanged`.
- `CalendarEditRules.createSlotOn` answers the slot a create on a day takes,
as Month's long press creates: from where the create may start,
`CalendarEditRules.createStartOn`, the policy's earliest start on the day,
optionally not before the current time on today, the first slot no entry
given shares, or where none is, the first sharing time only with entries
the policy lets a create share, every entry where it allows overlaps; each
a slot the rules admit, the booking rules included, and null where they
admit none. `CalendarView`'s long press in Month and
`CalendarController.createOn` take their slot from it.
- `CalendarView.onCreateRefused` takes a `CalendarCreateRefusal`, and no view
opens a create the edit rules refuse: the day a create was asked on, the
range it asked for, or for a day the first slot of the hours a create there
could take, and the problems the rules answer for that range
(`CalendarScheduleCheck.problems`). Month's long press and
`CalendarController.createOn` report it for a day whose slots the rules all
refuse, a create range in Week or Day for a range the policy refuses when
let go or the booking rules refuse when asked again, a press in Week or Day
held, or a mouse's moved, as a create's would be, on an empty step or strip
cell the rules refuse, for that step or the day's all-day range, and
Agenda's add button for a slot the booking rules refuse when asked again.
Where the host takes no refusals, such a press claims nothing, as before,
and a touch held there and dragged scrolls the grid.
`CalendarWorkspace` shows the first problem's message as the entry form
words it (`CalendarEntryForm.scheduleProblemMessage`), and
`createRefusedMessage` where there is none.
- `CalendarEntryReader` is the read side of a store: listenable, it answers
`zone`, `entriesOn`, `entriesBetween`, `dayHasShownEntries`, `isPending`,
`storedEntry`, `isRead` and `readFailed`, and takes `prefetch` and `retry`.
`CalendarStore` extends it, and a host's reader, such as one filtering a
store, extends it in a `final` or `base` class. `statusOf` answers the load
state of any range of days, walked from `isRead` and `readFailed` by
default, and `loadErrorOf` its read error, null by default; a store answers
its shown range's `status` and `loadError`, and a `CachingCalendarStore`
any other range from its days and their failure marks.
- A reader reports stale days, a `CalendarStaleDays` of one day or more or
of every day, to the listeners `addStaleDaysListener` registers and
`removeStaleDaysListener` removes, through `notifyStaleDays`, and `isStale`
answers whether a day is one only a `prefetch` reads again, true by
default; a widget asks it of the days reported as the report arrives and
again after the frame, so a reader reports a day again once `isStale`
comes to answer true for it; a reader over other readers forwards both
registrations to them and answers `isStale` from theirs. A
`CachingCalendarStore` reports, as each
call into it ends, the read days the call left changed, a zone change's
excepted, and the read days a show or a refresh's failed read leaves stale
outside the shown range, and its `isStale` answers true for a read day
outside the shown range that is changed, not marked `readFailed` and under
no read in flight. A `MemoryCalendarStore` reports none, and its `isStale`
answers false.
- A host store that declares a member named `statusOf`, `loadErrorOf`,
`addStaleDaysListener`, `removeStaleDaysListener`, `notifyStaleDays` or
`isStale`, which `CalendarStore` now inherits from `CalendarEntryReader`,
no longer compiles where its signature is no valid override of the
reader's member, and otherwise overrides it.
- A step of Week or Day that moves the range the calendar shows clears the
block selection over a `MemoryCalendarStore` too, as it does over a
`CachingCalendarStore`.
- Agenda's failed row gives as `CalendarFailureState.error` its own day's
read error (`loadErrorOf` of that day), which over a `CachingCalendarStore`
is the error of the failed read that marked it, and over a host store that
does not override `loadErrorOf` is null unless the store shows that day
alone; it gave the shown range's `loadError`, null while that range was
ready.
- After a change at the source, the views, the calendar card and the
pickers read again, after the frame, the changed days they show outside
the range the store shows, which the store reports stale, one read for
each run of them. After a refresh whose read fails, where a widget over
the store shows days outside its shown range and reads them again, as
Day's card, Agenda's list or a host's picker over the same store does,
the first answer to those reads has the store read its shown range again,
and where that read fails too, the shown range fails.
- In Week and Month, `CalendarView`'s timed grid and month board ask the
store for the days they show, through `prefetch`, after the frame that
brings them those days, as Day's calendar card and Agenda's list already
ask for theirs, and their failure state's retry is a `retry(first, last)`
of those days, where it was `retry()`. A `MemoryCalendarStore` reads
nothing, and a `CachingCalendarStore`'s `prefetch` sends nothing where the
read of its `show` covers those days; a host store whose `prefetch` reads
again days a read in flight covers sends a second read of them at each
step.
- `CalendarDayPicker.store` and `CalendarDateTimePicker.store` take any
`CalendarEntryReader`, a store or a reader of the host's own, so a
`store:` argument still compiles; code that reads a picker's `store` as a
`CalendarStore` no longer compiles and needs the store itself.
- `CalendarEntryTapDetails` is declared in
`package:widgets_extended/calendar/views/view_details.dart`, beside the
other details the views report, and the calendar barrel shows it from
there, so code that names it through a barrel still compiles; code that
imports it from `calendar/composition/calendar_view.dart` imports
`calendar/views/view_details.dart` instead.
- Added `calendar_kit`, experimental as the calendar is: its API may change
in any release, a patch release included, until it is declared stable. Its
barrel, `package:widgets_extended/calendar_kit/calendar_kit.dart`, which
`package:widgets_extended/widgets_extended.dart` re-exports, gives the parts
a calendar screen is built from around `CalendarView`, generic over the
entry payload: the kit theme, `CalendarKitThemeData`, which the parts read
from a `CalendarKitTheme`, else a `CalendarKitThemeExtension` in the
Material theme, else defaults derived from the ambient calendar theme and
colour scheme; the kit strings, `CalendarKitLocalizations`, with the US
English `DefaultCalendarKitLocalizations`; `CalendarSettings`, whose
`editPolicyFor` builds the edit policy the settings give;
`showCalendarSettings` and its `CalendarSettingsSheet`, of six section
widgets an app may place on their own, the time zone section's manage mode
held in a `CalendarZoneManagingController`; `CalendarScheduleEditor`,
`CalendarScheduleHeading`, `CalendarScheduleSummary` and
`CalendarScheduleOverlapNotice`, the notice styling each card with the
`CalendarKitEntryStyle` an app's `entryStyleOf` gives its entry; the entry
form, `CalendarEntryForm`, which creates, edits or shows an entry over
those schedule parts, and which `showCalendarEntryCreateForm`,
`showCalendarEntryEditForm` and `showCalendarEntryDetails` open in a sheet,
its fields made by an app's `CalendarEntryFormDelegate`, with
`showCalendarEntryDeleteConfirmation`, the dialog it asks in before a
delete; `CalendarSchemaFormDelegate`, a form delegate whose fields
`CalendarFormFieldSpec`s describe, each a choice, a text, a long text, a
list of names, a link or a switch; `CalendarKitEntryBuilders`, the
bundle of a view's block, chip and card builders, which build a
`CalendarKitEntryBlock`, a `CalendarKitEntryChip` and a
`CalendarKitEntryCard`, each drawing these parts of an entry's
`CalendarKitEntryStyle`: its tint behind it, its edge down a block's or a
chip's leading side, its icon in a card and in a chip's card form, and its
summary lines in a block and a card; and `CalendarWorkspace`, the body of a
calendar screen, a `CalendarView` with a settings button in its header, the
settings sheet, the entry forms and the delete confirmation, whose state,
`CalendarWorkspaceController`, holds the store, given or made over a data
source, the calendar's controller, the zones and the settings, and whose
`createOnSelectedDay` an app's add button calls. The form delegate's
`moveFailureMessageOf` words a failed move the workspace shows, and the kit
strings' `settingsTooltip`, `createRefusedMessage` and
`createReadFailedMessage` give its settings button's tooltip and its
messages that a day takes no new entry or could not be read.
- Added `CalendarThemeExtension.themeOf`, the calendar theme a
`CalendarView` under a context draws with: the nearest `CalendarTheme`'s,
else the Material theme's `CalendarThemeExtension` or the theme its
`ColorScheme` gives, else `CalendarThemeData.builtIn`.
- Added a create's kind picker to the kit: `showCalendarEntryCreateForm`
takes `kinds`, a list of `CalendarEntryKind`s, each a label, a payload, a
colour and an optional icon and description, and where it is not empty
opens the sheet on a picker of them under the new entry's heading and the
range's days and times; a tap on a kind grows the same sheet into the form
on a draft of that kind's payload and colour, over the kit theme's
standard motion. The form's action beside Save is then Back, which runs
that motion back to the picker, keeping the times the form held for the
next pick's draft; `CalendarEntryForm.onBack` gives any form that Back,
called with the schedule the form holds. `CalendarWorkspace.draftKindsOf`
gives the kinds of each create the workspace opens. A draft's form is
headed `CalendarKitLocalizations.newEntryHeadingOf` the kind its fields'
`kindLabel` names, "New Task" for a Task, and the kit strings gain it and
`backLabel`. The entry form's title, and the schema
delegate's text fields and dropdowns, now show under a label as the
schedule editor's Start and End rows do, in boxes of the same outline,
corners, height and text, through `CalendarLabeledFormField` and its
`decorationThemeOf`, `dropdownContentPadding` and `inputStyleOf`; a schema
switch's label lies beside it in a box of that outline. Code that found a
title or schema field through its `InputDecoration.labelText` finds it under
its `CalendarLabeledFormField` instead. The settings sheet's overlap switch
is now the small switch its AM/PM switch is, right after the section's
title.
- Changed `CalendarSettings.allowsOverlaps` to default to true, so a
calendar's settings, the kit's settings sheet and a
`CalendarWorkspaceController` made without settings let entries overlap
unless told otherwise; `CalendarSettings()` now builds an edit policy of no
part, where it built one of `NoOverlapsPolicy`.
- Added `CalendarWorkspace.onEntryTap`, for an app that shows its entries on
screens of its own: where given, a tap on an entry in Week, Day or Month
reports to it and opens no form. Added `offersOverlapSection` to
`CalendarSettingsSheet` and `showCalendarSettings`, and
`CalendarWorkspace.settingsOffersOverlapSection`, true by default: false
leaves the overlap section out of the settings sheet, for an app whose edit
policy fixes whether entries may overlap.
- Added `CalendarView.dayCreatesAllDay` and
`CalendarWorkspace.dayCreatesAllDay`, false by default: true makes a create
on a whole day, Month's long press and `CalendarController.createOn` (so
`CalendarWorkspaceController.createOnSelectedDay`), report an all-day range
over the day instead of its first free step, as a create across Week's strip
does, or a refusal where the edit policy lets no entry start at the day's
start. For calendars of dates, such as due dates.
- Added recurrence to the calendar kit and the calendar: `CalendarRepeat`,
how a series repeats, and `calendarRecurrenceSummaryOf`, which words it;
`CalendarRepeatField`, the repeat field the entry form shows; and
`showCalendarEditScopeChoice`, which asks whether a change reaches an
occurrence, it and the following ones, or all of them. `offersRepeat` on
`CalendarWorkspace`, `CalendarEntryForm` and the create and edit openers
shows the field over a store that allows series, and `seriesHorizonDays`
sets the days a series write is checked over. Moving, resizing, saving or
deleting an occurrence asks its scope and writes it through the store's
series writes. The default and styled entries mark an occurrence with
`CalendarThemeData.repeatIcon`, heard as
`CalendarLocalizations.repeatingEntryLabel` words it, and the form and the
workspace word a refused series write by its first refused occurrence's
date and problem.

## 0.0.35

- **BREAKING** `AnimationState` gains a required `family` field
(`TreeAnimationFamily`, newly exported): the animation family whose style
spec times the state, declared at the install site. External constructions
of `AnimationState` must now pass it; states obtained from
`TreeController.getAnimationState` simply carry the new field.
- Added `avoidStickyHeaders` to `TreeController.animateScrollToKey`. When
true, the target lands just below the sticky band its own pinned ancestors
will form after the scroll instead of under it, and alignment works against
the viewport minus that band (bottom alignment is unchanged); the default,
false, keeps today's landings. `TreeController.stickyInsetOf` exposes the same
settled-extent inset for callers composing their own scroll math, and
`maxStickyDepthAcrossHosts` reports the largest `maxStickyDepth` among the
attached slivers.
- Changed: a pinned sticky header is no longer clipped to its own box when
the clip would cut nothing (the header is neither clamped by the paint region
nor mid-extent-animation). A header row whose child paints outside its box (a
shadow, an overflowing badge) now shows that overflow while pinned, matching
how the same row paints in flow; an app that relied on the pinned clip to
contain overflow should clip inside its own row widget.
- Fix: every reorderable row was wrapped in `Opacity(1.0)`, whose render
object is a compositing boundary at any alpha above zero, so each visible row
carried its own `OpacityLayer` on top of the package's `RepaintBoundary` and
`addRepaintBoundaries: false` could not remove it. The hide is now a
`Visibility` (size, state and animation maintained), which adds no layer and
also excludes focus while hidden: a focused field in the dragged row no
longer keeps primary focus while invisible.
- Changed: while the drag preview is shown (`showDragProxy: true`, the
default, or a `dragProxyBuilder`), the dragged subtree's in-place rows are
sized placeholders for the drag instead of hidden live copies, so row content
is inflated exactly once. Row `State` inside the dragged subtree is recreated
at lift and at drop unless the row content carries a `GlobalKey`, which now
migrates the element intact. A `GlobalKey` inside a row previously broke the
lift with a layout-phase assertion.
- Fix: a drag started on a sticky-pinned header resolved its drop target
against the content scrolled beneath the pinned strip. The drop probe now
consults the pinned band first, matching hit-testing, so the header itself is
the target while the pointer stays inside its band.
- Fix: standalone animations spawned by expand/collapse mutators (partial
reversals, nested-subtree exits, bulk continuations) ran on the `enterExit`
family's timing while the mutator's own kill switch read `expandCollapse`.
Each install site now declares its family and the standalone ticker resolves
the declared family through the live style, so restyling either family at
runtime retimes exactly its own in-flight states.
- Fix: measuring rows above the viewport shifted the content under the user by
the estimate-versus-measured residual, and `animateScrollToKey` landed off by
it. Layout now emits an anchor-preserving `scrollOffsetCorrection` for that
residual and `animateScrollToKey` snaps to the settled offset after the frame.
- Fix: a row taller than the cache extent left a viewport-sized hole below it,
because layout admission charged the leading row's out-of-window part against
the cache budget.
- Fix: `animateScrollToKey` issued right after a mutation (`insertRoot`,
`expand`) clamped to the pre-layout `maxScrollExtent` and rode its whole
duration to the wrong place. It now waits one frame for stale geometry and
follows in-flight tree animations to settled geometry.
- Fix: a superseded `animateScrollToKey` reported true while the position landed
elsewhere. Every scroll the controller starts is now single-flight in both
directions; a cancelled scroll resolves false.
- Fix: `expandAll(maxDepth:)` and `collapseAll(maxDepth:)` acted on group
direction instead of post-flip visibility, growing rows back under parents
that stayed collapsed or dragging still-visible rows to zero;
`collapseAll(maxDepth: 0, animate: false)` no longer empties the order.
- Fix: `expandAll` or `collapseAll` reversing an in-flight group re-targeted the
rows' animation envelopes without rebasing them, so the surviving rows popped
at the reversal. All four reversal sites now capture each row's painted extent
first.
- Fix: a row resized while a reversal was collapsing it (`collapse` during its
own `expand`, or `collapseAll`) jumped up to its new height mid-collapse; the
captured extent now stays the terminus.
- Fix: `expand` reversing an in-flight collapse left the animation caches stale
until the group completed, so the reversed rows were not treated as animating.
- Fix: an `expand` or `collapse` whose members were all pending deletion still
ran an empty animation group for a full duration (render cache off, one forced
layout per frame).
- Fix: `expand(animate: false)` during that subtree's collapse spliced the new
descendants as one block after the parent, misordering them against the
children still in the order.
- Fix: re-inserting a mid-exit node under a collapsed parent left a permanent
visible row.
- Fix: re-inserting an existing key under a comparator placed it one slot to the
right of its sorted position.
- Fix: a same-parent relocation notified only the moved key, so displaced
siblings kept stale positional inputs.
- Fix: `moveNode` to a different depth left rows collapsed earlier in the same
handler rendering at their pre-move depth.
- Fix: an inherited-widget read inside `nodeBuilder` (`Theme.of`) never
refreshed mounted rows when the inherited value changed.
- Fix: moving a `GlobalKey`-carrying widget out of a row dropped the row's
render box twice, once by the element and once by the framework.
- Fix: `syncRoots` computed root insert indices before its deferred removals, so
an exiting root was teleported to the bottom by the final reorder. Root
removals are now eager except for a root whose subtree holds a node moving
elsewhere.
- Fix: `syncRoots` purged a node moving out of a removed intermediate root
instead of deferring that removal until after the move.
- Fix: during bulk `expandAll`/`collapseAll` frames the sliver under-reported
its paint extent from stale per-row slots, rejecting taps below it and letting
a following sliver paint inside the tree.
- Fix: rows after the collapsing subtree were never admitted to layout during a
bulk `collapseAll`.
- Fix: the drop-target lookup over a slot the make-room preview had closed
resolved to the hidden dragged row instead of the row painted there.
- Fix: a settled exit ghost stayed painted and pinned for the whole of a drag
while a make-room preview was held.
- Fix: a settled edge ghost under a held make-room preview was painted by
neither paint pass, vanishing until the next layout.
- Fix: an exit-ghost anchor was painted twice per frame, the second paint
replacing the first's placement (no horizontal slide, wrong clip and z-order).
- Fix: a row sliding into a collapsed on-screen parent reported its stale
pre-move slot to `localToGlobal`, semantics and focus traversal for the
slide's duration.
- Perf: the bulk-only layout fast path fell off on every frame because its
per-row extent estimate never matched the measurement; the estimate is now the
measurement's own product form.
- Perf: K inserts under one parent inside `runBatch` built the sibling refresh
set K times (O(K * S)); it is built once per parent at batch exit.
- Perf: `syncChildren` no longer performs an O(N) list insert per inserted key.
- Changed: re-adding a mid-exit node with default flags restores the node, not
its in-flight subtree, matching `remove(animate: false)` followed by a fresh
add. Pass `preservePendingSubtreeState: true` to restore the subtree (the
declarative sync layers already do).
- Fix: a drag whose scrollable swapped its `ScrollPosition` mid-drag (the
`physics: isDragging ? const NeverScrollableScrollPhysics() : ...` pattern
does this on the first drag notification) stopped re-resolving the drop target
on external scrolls, because the session's listener stayed on the old
position. The subscription now follows the live position on every pointer
sample and autoscroll tick, and the new
`TreeReorderController.notifyScrollableChanged` (called by
`SliverReorderableTree` from the dragged row's `didChangeDependencies`)
re-binds it in the swap's own frame.
- Fix: under a `SliverPadding` (or any sliver that insets the tree in the cross
axis) the drag proxy spanned the whole viewport instead of the tree's band,
the x-aware drop resolution read the pointer offset by the inset, and the card
jumped by the inset at release. `ReorderRenderPort` gains
`crossAxisGlobalOrigin` and `crossAxisExtent`, which the proxy band and the
depth hint now use; `dragProxyBuilder`'s documented content width is
`sliverCrossAxisExtent - indent` (identical numbers for an unpadded tree).
- Fix: hot reload left mounted rows rendering the old `nodeBuilder` output
whenever an ancestor handed the same `SliverTree` instance down (the `child`
pass-through of `AnimatedBuilder`, `ValueListenableBuilder` and
`AnimatedTheme`), and when the ancestor built a fresh instance the reload
re-inflated every row, discarding row `State`. Rows now refresh in place on
every reload in both shapes and keep their `State`.

## 0.0.34

- **BREAKING** `SectionedListController.addItem` and `setItems` now throw
`ArgumentError` for an item key that belongs to another section, instead of
silently moving the item out of it. Use `moveItem` to move an item between
sections; re-adding an item to its own section is unchanged.
- **BREAKING** `SectionedListController.addSection` now throws `ArgumentError`
for a section key that already exists, and validates `items` before mutating,
so a rejected call no longer leaves an empty section behind. Re-adding a
section that is animating out still cancels its removal.
- Fix: a downward drag onto a collapsed or leaf row committed the node as that
row's sibling instead of into it. The probe was landing in the gap the
make-room preview had just opened and re-resolving against the row below it.
- Fix: starting or moving a drag between a structural mutation and the next
frame could throw a `RangeError` or report another row's geometry, because the
row lookup read layout caches the mutation had invalidated.
- Fix: `animateScrollToKey` with `AncestorExpansionMode.animated` kept driving
a disposed `ScrollPosition` when the scrollable was rebuilt mid-scroll, which
asserted in debug and silently abandoned the scroll in release.
- Fix: three defects in `TreeSyncController`'s expansion memory let a sync
override the user's expand or collapse across a remove and re-add: a
descendant hidden under a collapsed ancestor lost its entry, a root re-added
without children was never restored once they arrived, and a second removal
while childless overwrote the remembered state.
- Fix: `SectionedSliverList` ignored `preserveExpansion`, because every sync
re-applied the initial-expansion policy to re-added sections. Sections now
come back as the user left them, matching `SyncedSliverTree`; pass
`preserveExpansion: false` for the old behavior.
- Fix: `TreeSyncController.syncMultipleChildren` destroyed a moved node's own
children when `animate` was false and the node's old parent was removed in the
same call.
- Fix: `SectionedListController.moveItem` brought back an item that was
animating out when given a `toSection`; the in-section form already refused.
- Fix: `SectionedListController.moveItem(toSection:)` with no `index` did
nothing when the item was already in that section, instead of appending it as
documented.
- Fix: disposing a `TreeReorderController` mid-drag and rebuilding with a new
one left the dragged row invisible and its drag proxy stuck in the overlay.
- Fix: the dragged row's hidden copy was still hit-testable, so a second finger
landing on it could cancel the drag or fire that row's tap handlers. Every
other row stays interactive.
- Fix: dragging a subtree taller than the scrollable's cache extent left blank
space where the make-room preview had shifted rows into view. Re-targeting the
gap now costs one layout, independent of frame rate.
- Perf: a batch of K animated mutations took K full visible-order snapshots to
stage one slide baseline. Measured on 4000 rows with 400 batched moves, 465ms
to 176ms.
- Perf: a drag suspended stale-row eviction for its whole duration, so every
row an autoscroll drag passed stayed mounted until the drop. Measured on 2000
rows over 200 frames, 143 mounted rows to 25 against a steady state of 18.
- Perf: scrolling inside a subtree whose sticky header is pinned rebuilt a
prefix sum over every visible row on each frame, because the header's own row
is mounted from outside the cache region.
- Added `SectionedListController.rememberedSectionKeys()`, the section keys
whose expansion state is held for a re-add. It replaces the undocumented
`debugSnapshotRememberedSectionKeys()`.

## 0.0.33

- Fix: removing a visible row that had never been laid out collapsed its
extent in one frame instead of animating out. The exit now starts from the
same estimate fallback the collapse path uses.
- Fix: a sticky header pinned while ENTERING snapped to full height instead of
growing in. The band takes the animated extent while entering; exiting stays
on the settled extent so the header retires by push-up.
- Fix: an entering root that took the sticky band over at a scrolled offset
popped in flush at the band top instead of sliding down into it.
- Fix: the pinned header vanished or mispositioned for the whole duration of
an `expandAll` / `collapseAll` that moved the offsets of a pinned section
whose header row sits outside the cache region.
- Fix: the sticky band went blank for the whole duration of a diff that added
or removed a depth-0 root. Animation membership no longer affects candidate
eligibility, and the 1-in-3 recompute throttle and the paint-time skip for
exiting headers are gone with it.
- Fix: a row that was both sticky and an exit-ghost anchor was painted by
neither pass while exiting; the sticky pass now paints exiting headers.
- Perf: sticky headers take one candidate walk per layout instead of two
(`identifyPotentialStickyNodes` and `computeStickyHeaders` are merged).
- Added `RenderSliverTree.debugLastPaintedStickyKeys`, the keys the sticky
paint pass actually painted this frame; assert-guarded.
- Fix: `TreeController.remove` did not flush a deferred visible-order rebuild
before reading the order, so inside `runBatch` its animated-versus-immediate
path gate read stale state. Only batched sequences were affected.
- Perf: the floating drag proxy is built once per drag session and
repositioned as a retained subtree instead of rebuilding on every pointer
move. Proxy content that self-drives motion or drag-state reactivity still
works, since the subtree stays mounted for the whole session.
- Fix: rebuilding `SliverReorderableTree` with a different
`TreeReorderController` mid-drag stranded the session, leaving rows shifted
and leaking its eviction pin, scroll listener and autoscroll ticker.
- Fix: a `TreeSyncController.syncRoots(childrenOf:)` that throws during
desired-tree validation left the internal desired-descendants set populated,
silently skipping removals in every later `syncChildren`.
- **BREAKING** `SyncedSliverTree.flat` now throws `ArgumentError` when
`parentOf` returns a key absent from `items`, listing every offending
(child, parent) pair; such items used to be silently treated as roots.
Returning null from `parentOf` is the explicit way to make an item a root.
- **BREAKING** `preserveExpansion` and `maxExpansionMemorySize` merge into one
`expansionMemory` parameter on `TreeSyncController` and all three
`SyncedSliverTree` constructors: the maximum number of removed nodes whose
expansion state is remembered for restore on re-add, 0 disabling the memory
entirely (default `TreeSyncController.defaultExpansionMemory`, 1024).

  Migration: `preserveExpansion: false` becomes `expansionMemory: 0`,
  `maxExpansionMemorySize: N` becomes `expansionMemory: N`, and both set
  becomes `expansionMemory: preserveExpansion ? N : 0`.
  `SectionedSliverList.preserveExpansion` and
  `SectionedListController.preserveExpansion` are unchanged.
- Added `TreeReorderConfig.enabled` (default true), the tree-wide runtime
reorder toggle: it disarms every handle, withdraws the reorder semantics
actions, refuses programmatic `TreeReorderController.moveTo`, and ends a drag
already in flight, with no change to any row's widget shape. It dominates
`canReorder`, which stays the per-row policy.
- **BREAKING** `SliverReorderableTree.indentPerDepth` and
`TreeReorderConfig.indentPerDepth` are renamed `indentWidth`, matching the
`TreeController` / `SyncedSliverTree` name for the same constant;
`SliverReorderableTree.indentWidth` is now `double?` defaulting to null, which
resolves to `TreeController.indentWidth` at drag start instead of a hardcoded
24.0. Behavior note: a tree rendering with the controller's default
`indentWidth: 0` no longer gets a phantom 24 px hint column, so pass
`indentWidth: 24.0` to keep the old mapping.
- Fix: the drag tunings (`autoExpandDelay`, `autoScrollEdgeZone`,
`autoScrollMaxVelocity`) on `TreeReorderConfig` / `SectionedReorderConfig` are
now live on rebuild instead of read once at construction. Each value is
captured per drag session, so a change applies from the next drag.
- Fix: dragging an EXPANDED parent now carries its whole visible subtree: the
in-place rows all hide, the proxy stacks a clone per visible descendant
(frozen at lift, drawing capped at one viewport), and all three settle glide
paths carry every subtree row. A custom `dragProxyBuilder` still styles only
the dragged row's portion.
- Fix: cross-depth drags are now seamless horizontally as well as vertically:
the proxy carries an animated left padding toward the drop target's column,
and every settle glide starts at the proxy's instantaneous visual cross offset
instead of a structural x. Internal:
`ReorderRenderPort.beginSlideBaseline` takes `baselineOverrides`, and
`startDrag` gained an optional `proxyCrossOffset` closure.
- **BREAKING** removed the `SyncedSliverTree.nodes` and `.snapshot`
constructors and `TreeSnapshot`; the three remaining input modes cover the
same ground. `withMove` callers apply the move to their own model: remove the
key from its old parent first, then insert at the reported index, which names
a FINAL-list position.
- Fix: `SectionedListController.moveItem(index:)` dropped `animate` on the
in-section path, so `animate: false` slid anyway. `reorderItems` and
`ItemView.moveTo` gained matching `animate` parameters.
- The declarative `SectionedSliverList` now skips the diff when `sections` is
the `identical` instance from the previous build; `itemsOf` is excluded from
the check and must be pure.
- Perf: `childrenOf` is consulted exactly once per node per sync, and is now
documented as required to be a pure function of its argument.
- Added `TreeSyncController.snapshotChildPresence()`: every live key mapped to
whether it has live children, with no per-node child-list copies.
- **BREAKING** drag handles are now placed by the CALLER: removed
`TreeRowDragMode` (with `TreeRowLongPressDrag` / `TreeRowHandleDrag` /
`TreeRowManualDrag`), `TreeDragHandleBuilder`, the `rowDragMode` /
`itemDragMode` / `sectionDragMode` config fields, `ReorderableNodeWrapper`,
the `wrap` parameter of `SliverReorderableTree.nodeBuilder`, and the
`draggable` members of `TreeItemView` / `SectionView` / `ItemView`, replaced
by `TreeDragHandle` and `TreeDelayedDragHandle` plus `TreeRowDragScope`.
`nodeBuilder` reverts to `(context, key, depth)` and every row is wrapped
unconditionally, so a row with no handle cannot be lifted but is still a drop
target with its reorder semantics actions.

  Migration:
  `nodeBuilder: (c, k, d, wrap) => wrap(longPressToDrag: true, child: row)`
  becomes `nodeBuilder: (c, k, d) => TreeDelayedDragHandle(child: row)`.
- **BREAKING** `TreeReorderConfig.rowDragMode` is replaced by
`buildDefaultDragHandles` (default TRUE, matching `ReorderableListView`), and
`SectionedReorderConfig` gets the per-kind pair `buildDefaultItemDragHandles`
/ `buildDefaultSectionDragHandles`; callers who never typed a drag mode need
no migration, while `.handle` / `.manual` callers set the flag false and place
a handle in their builder. Behavior notes: a `canReorder`-refused grip now
renders visibly (disarmed) instead of hidden with reserved width, and a handle
drag accepts on distance in ANY direction.
- Fix: grab geometry when a drag starts on a PINNED sticky header (the card
jumped on pickup and the proxy rendered at the wrong height).
`ReorderRenderPort` gained `paintedRowBounds(key)`.
- Fix: `.hierarchy` input reversed the ROOT order for multi-root input
(`[a, b, c]` came out `[c, b, a]`); child order was unaffected.
- `TreeItemView` gained `indexInParent`, `siblingCount`, `isFirst` and
`isLast`, all live-space (siblings animating out are excluded).
- Fix: rows now rebuild when a sibling insert, removal, reorder or move shifts
their position; sibling mutations declare the whole sibling list as affected.
- **BREAKING** removed `TreeItemView.watch`, `SectionView.watch` and
`ItemView.watch`: rows already rebuild when their own rendered inputs change,
so read the properties inline. The controller payload listeners and
`TreeNodeBuilder` are unaffected.
- `TreeController` gained an expansion-listener channel:
`addExpansionListener` / `removeExpansionListener` report `(key, isExpanded)`
for every state flip, `expandAll` / `collapseAll` included. Node lifecycle
resets are silent, and `runBatch` coalesces per key.
- `SyncedSliverTree` gained `onExpansionChanged` (its own initial expansion
pass is silent), `initialNodeExpansion` (per-node initial policy
`(key, item) -> bool?`, null defers to `initiallyExpanded`), and
`onControllerCreated` (one-shot handover of the internal `TreeController`
after the first sync; do not dispose it).
- **BREAKING (behavior)** the no-op rebuild fast path compares only the mode's
collection instance, not the extractor callbacks (`keyOf`, `childrenOf`,
`parentOf`), which must now be pure functions of their input. Pass a new
collection instance to signal change, the `ListView.children` convention.
- Fix: starting a drag while a previous drop's slides were still running left
drop-target resolution on an O(rows) scan per pointer event for the whole
drag. Edge ghosts now retire on FLIP-slide state via the new
`TreeController.hasActiveFlipSlides` / `getFlipSlideDeltaNid`; painted
positions, hit-testing, retention and overreach still read the composed
`hasActiveSlides` / `getSlideDeltaNid`.
- Fix: a row sliding IN from off-screen during a drag popped in at the
viewport boundary instead of gliding in from beyond the edge, because the
slide-install path mistook a held make-room offset for an in-flight slide.
The same misread also installed pointless slides for rows off-screen on both
sides of such a mutation.
- Perf: `expand()` and `collapse()` on an idle tree no longer pay an
O(subtree) slide-baseline staging cost per call, and `collapse()` walks its
visible descendants once instead of twice. Behavior is unchanged whenever
slides are active.
- Perf: `getIndexInParent` is now O(1) amortized instead of an O(siblings)
scan per call, so drop-target resolution during a drag and the per-row
semantics-action builders no longer rescan wide sibling lists. The live-space
contract and return values are unchanged.

## 0.0.32

- Fix: parent rows that render their child count now refresh whenever the count
changes, not only when `hasChildren` flips. Previously a parent kept its
pre-removal count after an animated child removal, most visibly as stale
`SectionedSliverList` header item counts.
- `TreeItemView` gained `liveChildCount` / `hasLiveChildren`, counts that
exclude children animating out for builders that want the settled state rather
than the painted state (`childCount` keeps matching the rows still on screen).
- **BREAKING** one `TreeAnimationStyle` now configures every animation family:
`expandCollapse`, `enterExit` (falls back to `expandCollapse`), `reorderSlide`,
`makeRoom` and `dropSettle` (fall back to `reorderSlide`). Removed in favor of
`animationStyle`: `TreeController.animationDuration` / `animationCurve`,
`TreeReorderController.slideDuration` / `slideCurve`, and the
`animationDuration` / `animationCurve` params on all `SyncedSliverTree`
constructors, `SectionedSliverList` and `SectionedListController`.

  Migration: replace `animationDuration: D, animationCurve: C` with
  `animationStyle: TreeAnimationStyle(expandCollapse: TreeAnimationSpec(duration: D, curve: C))`,
  and `animationDuration: Duration.zero` with
  `animationStyle: TreeAnimationStyle.disabled`. Use
  `TreeAnimationStyle.uniform(duration:, curve:)` for one spec everywhere.
- **BREAKING (behavior)** the zero-duration kill switch is per-family: a family
resolving to `Duration.zero` snaps and dominates explicit per-call durations,
and each drag family gates on its own spec (so `dropSettle` glides still run
when `reorderSlide` is zeroed). A zero family creates no motion but no longer
drops other families' in-flight slides; restyling `reorderSlide` to zero at
runtime still stops in-flight slides.
- **BREAKING (behavior)** uniform defaults: all five families now default to
300ms / `Curves.linear`, from one shared `TreeAnimationStyle.defaultSpec`. The
old per-family defaults, now gone, were 300ms / `Curves.easeInOut` for
expand/collapse and 220ms / `Curves.easeOutCubic` for slide and preview; pass an
explicit spec to restore either.
- `reorderRoots` / `reorderChildren` gained per-call `slideDuration` /
`slideCurve` overrides and now read the `reorderSlide` family, so keyboard
reorder semantics actions animate consistently with `moveNode`. Sync-driven
moves and reorders keep riding `expandCollapse` to stay in lockstep with
same-batch extent animations.
- `moveNode` / `animateSlideFromOffsets` / `setReorderPreview` /
`clearReorderPreview` timing params are now optional, defaulting to the style's
family specs.
- Fix: `expandAll` / `collapseAll` completion no longer reports the finished
bulk group's members as still animating.
- Perf: `setReorderPreview` scans only the visible order and memoizes unchanged
drop slots, so pointer-dwell re-sends skip the target recomputation entirely.
- Perf: `findRowAtPaintedY` uses an O(window) bounded scan during drags instead
of an O(visible) scan per pointer event. `maxActiveSlideAbsDelta` is now
test-only; production reads the new `composedSlideAbsDeltaBound`.
- Drag-and-drop example: the duration slider restyles live.

## 0.0.31

- **BREAKING** the drop-indicator line is gone; the make-room preview is now
the only drop-feedback paradigm. Removed `SliverReorderableTree`'s
`showDropIndicator`, `dropIndicatorColor`, `dropIndicatorThickness`,
`makeRoomOnDrag` (always on), and `draggedOpacity` (the dragged row's
in-place copy is always hidden so its slot can close).
- **BREAKING** `SliverReorderableTree.showDragProxy` now defaults to `true`,
because make-room hides the dragged row and without a proxy nothing follows the
pointer. The proxy renders in the root `Overlay` outside the row's ancestry,
so Material rows need a `dragProxyBuilder` re-providing a `Material`
ancestor.
- Consequence of the two above: drags are now CARD-ANCHORED by default, so slot
selection probes at the floating proxy's midpoint rather than the raw
pointer. Pass `showDragProxy: false` for the raw-pointer probe.
- `indentPerDepth` is retained, but now serves only the pointer-x to drop-depth
mapping at subtree boundaries.

## 0.0.30

- Internal refactor of the drag-and-drop reorder stack into per-session
collaborators; no public API changes.
- Perf: fewer render-tree lookups per pointer move during drags.
- `startDrag` against an already-unmounted scrollable now returns `false`
instead of asserting.

## 0.0.29

- Touch-first drag anchoring: slot selection follows the floating card's
midpoint in make-room + proxy sessions (the finger hides under the card).
- Fix: handle-drag grab geometry skew caused by touch-slop acceptance.
- Mid-drag gesture-mode swaps now cancel the session cleanly.
- Fix: throw when a drag ends after the scrollable was unmounted.
- Added opt-in `SliverReorderableTree.hapticsOnDrag`.
- Workspaces example: handle-mode / touch-mode toggle.

## 0.0.28

- Re-resolve the drop target on any scroll (wheel / trackpad / autoscroll),
not just pointer moves.
- X-aware drop depth at subtree boundaries (pick nesting level from the
pointer's horizontal position).
- Hover-dwell auto-expand of collapsed drop targets (`autoExpandDelay`).
- Reorder semantics (accessibility) actions on wrapped rows.
- Floating drag proxy (`showDragProxy` / `dragProxyBuilder`); drops settle
from the release position instead of replaying the old-slot slide.
- Make-room preview (`makeRoomOnDrag`): rows part to open a paint-only gap
at the prospective slot; the drop lands with zero jump.
- Eliminate drop-zone dead zones ("returns here" targets, two-zone split
under `into` vetoes) and section-boundary gap oscillation.
- Discard FLIP baselines staged without a following mutation.
- Added `TreeController.liveChildCount` / `liveRootCount`.

## 0.0.27

- **BREAKING** drag-and-drop reorder API refactor: `TreeReorderController`
is key-only (`<TKey>`), `startDrag` takes a `ReorderRenderPort` and
returns `bool` for policy refusals, and `TreeDropTarget` is purely
semantic (indicator geometry derived by the widget layer).
- Added `SliverReorderableTree.showDropIndicator` to disable the built-in
indicator line.
- Added `TreeController.hasLiveChildren` / `hasComparator`.
- Fix: double-invoked drag-UI teardown in `SliverReorderableTree`.

## 0.0.26

- `TreeSyncController` / `SectionedListController`: syncs now diff against
controller truth; a desired list that still contains a removed (mid-exit) key
resurrects it. Derive mirrored state from live reads (`getLiveChildren` /
`liveItemsOf`) to preserve imperative removals.
- `TreeController.animateScrollToKey`: animated-mode scrolls are now
single-flight: starting a new scroll cancels the one in flight (its future
resolves false).

## 0.0.25

- Animate same-parent reorders in `SyncedSliverTree`.

## 0.0.24

- Fix: reparenting between a non-collapsed and a collapsed node.

## 0.0.23

- Fix: occlusion / z-order of a tall card reparented into a collapsed section.

## 0.0.22

- Fix: reparenting into collapsed section.

## 0.0.21

- Minor bug fixes.

## 0.0.20

- Minor clean-ups.
- Minor bug fixes.

## 0.0.19

- Fix: orphaned animation entry staying during quick filtering.
- Perf: minor optimizations.

## 0.0.18

- Fix: `SyncedSliverTree` / `TreeSyncController` reparent animation skip when
parent is deleted.

## 0.0.17

- Use animated `moveTo` in `SyncedSliverTree`.

## 0.0.16

- `SectionedSliverList` public surface trimmed and restructured. Same underlying
engine; new ergonomics.
- Added animations to `moveTo`.

## 0.0.15

- Fix: root node ordering regression caused by switching from recursive to
iterative. Root nodes were being reversed.

## 0.0.14

- Fix: animation of nested collapsing/expanding nodes when parent collapse or
expand state is toggled mid-animation.
- Fix: animation collapse-expand-collapse behavior.

## 0.0.13

- Added `SectionedSliverList`: a header + items convenience sliver built
on top of `SliverTree`.
- Fix: animation issue when adding/removing many times quickly.
- Fix: visible-subtree-size cache desync across all node-purge paths.
- Fix: node removal desync.
- Replace recursive code with iterative.
- Added various tests.

## 0.0.12

- Fix: missing case to clip content above viewport when at max extent.
- Fix: animation skip when drag and dropping a collapsing node.
- Perf: optimized collapsing of nodes with many children.
- Fix: visual flicker when collapsing a node with many children.

## 0.0.11

- Stale node eviction.
- Fix: scroll-to-node jump.

## 0.0.10

- Perf: optimized expansion of nodes with many children.

## 0.0.9

- Fix: re-insert animation regression.
- Fix: expansion persistence regression.

## 0.0.8

- Added `animateScrollToKey`: scroll to node by key.
- Various fixes and optimizations.

## 0.0.7

- Added `SyncedTreeNode` and new constructors.

## 0.0.6

- Refactor `TreeMapView` into `SyncedSliverTree`.

## 0.0.5

- Added test for expansion memory during animated removal and re-addition.

## 0.0.4

- Fix: expansion state for multi-sync.

## 0.0.3

- Fix: expansion state history.

## 0.0.2

- Fix: expanding a child node that has a collapsed parent (previously ignored
expansion).
- Made child sync recursive for `SyncedSliverTree` and `TreeSyncController`.

## 0.0.1

- Added `sliver_tree`: a node based sliver that supports tree-like nesting for
data.
