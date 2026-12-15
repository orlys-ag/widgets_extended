---
paths:
  - "lib/scheduling/store/*.dart"
  - "lib/scheduling/store/**/*.dart"
---

# scheduling architecture: store

The contract of `CalendarEntryReader`, `CalendarStore` and its two stores, and of the slot search and the conflict report over a reader. The layer's imports are in `scheduling.md`'s table, and the conventions every layer follows in `scheduling.md` and `shared-calendar-conventions.md`.

- **`CalendarEntryReader`** is the read side of a store: listenable, it
  answers `zone`, `entriesOn`, `entriesBetween`, `dayHasShownEntries`,
  `isPending`, `storedEntry`, `isRead` and `readFailed`, and takes
  `prefetch` and `retry`. Its `statusOf` of a range is failed where a day
  of it is `readFailed`, loading where one is unread, and ready otherwise,
  a range of no day included, and its `loadErrorOf` is null; a store
  answers its shown range's `status` and `loadError`, and the caching store
  any other range from its days and their marks, with the error of the
  latest failure marking them. A reader reports stale days, a
  `CalendarStaleDays` of one day or more or of every day, to each listener
  `addStaleDaysListener` registers, once per registration, in order, a
  listener's throw reported through `FlutterError.reportError`, and none
  removed before its turn; `isStale` answers whether a day is one that
  only a `prefetch` reads again, true by default. `CalendarStore` extends
  it; a host's reader extends it in a `final` or `base` class and is kept
  across builds, and one over other readers forwards the stale-days
  registrations to them and answers `isStale` from theirs. A reader is a
  `CalendarBookingReader`: its `visitBooked` visits the entries it shows
  booked on a set of resources over a range of days, each once, by
  default from `entriesBetween` of those days, examining every entry of
  them; a reader over a larger source overrides it. Its `visitEntries`
  visits every entry it shows over a range of days, whatever its
  resources, each once, by default from `entriesBetween` of those days;
  the booking reader's own default visits none, so a host's booking
  reader holding entries overrides it. Its
  `visitAvailability` visits the availability it holds over a range of
  instants, a stretch at a time, none by default, and a null one where
  the reader does not know it; a reader over other readers forwards it.
- **`CalendarStore`** is listenable, and answers the entries covering a
  range, the load state of the range the calendar shows, and writes. A
  shown range holds one day or more: `show` throws an `ArgumentError` for
  a last day before the first. A listener's throw is reported, whatever
  `Listenable.onError` does, and the other listeners are notified: it
  fails no write and escapes no call into the store. `allowsSeries`, false
  by default, answers whether the store may hold series, whose occurrences
  it answers as entries, whether or not it holds one now, and
  `storedSeries`, null by default, the series an id names. Its
  `conflictPolicy`, null by default, is the policy its
  `occurrenceConflictsBetween` asks; setting one not `==` to it notifies
  once. That query answers none where the store may hold no series or the
  policy is null, and otherwise asks a `CalendarStoreConflictReport` over
  the store and the policy for the occurrences alone, at the device's time
  on the store's clock, and answers a `CalendarOccurrenceCheck` of the key,
  the times and the problems of each conflict, in the order of their
  starts, then of their dates, then of the report's answer.
- **Hours and the zone.** The store holds the calendar's one copy of its
  hours, which its writes must lie in, and the zone whose clock it reads
  them on; a set of other hours notifies, and a set of another zone refiles
  the entries and notifies once. `allowsDeviceZone`, true by default,
  answers whether the zone may be set to null, the device's clock: where
  it is false the setter throws an `ArgumentError` at null, in every
  build, changing nothing and notifying nothing.
- **Writes.** An entry has one write in flight at most, and a write on an
  entry that has one sends nothing and fails. Every write completes once
  the store's source, a data source or the store itself, has stored it,
  with what the source stored, or fails to its caller; a failed move,
  resize or delete shows the stored entry again.
- **Series writes.** `createSeries`, `updateOccurrences` and
  `deleteOccurrences` fail with an `UnsupportedError` by default. A store
  that commits within the call, the in-memory store or a host's own, mixes
  in `CalendarSeriesTemplate`, whose writes run within the call the
  pipeline every store shares (the rules' clock, the taken id or the
  live occurrence, the whole-series lock, the edit), then the store's
  check of the edit (`seriesEditChecks`, by default the check over the
  store's own reads, each day read where its `isRead` says so), then its
  synchronous `commitSeriesEdit` of the checked `CalendarSeriesEdit`, so a
  refused write commits nothing and no write plans before the one before
  it has committed; its `createSeries` holds a series naming no zone as
  naming the store's. The caching store over a series source runs the
  same pipeline from its write coordinator, at the call and after every
  wait, with its own refusal of a write in flight. `updateOccurrences`
  takes a
  `CalendarOccurrenceEdit`, the edited occurrence's entry with its scope
  and an optional rule and ending, and changes each field in which the
  entry differs from the occurrence shown; `deleteOccurrences` takes a
  `CalendarOccurrenceDelete`, an occurrence's id with its scope. A
  `CalendarEditScope` of
  `thisOccurrence` writes as the existing writes do, `thisAndFollowing`
  ends the series before the occurrence's date and starts a new series
  from it carrying the change, and `all` changes the series in place
  under its id, each acting as `all` from the series' first date; a day
  move with no rule given takes the rule's `shiftedBy`, a kept ending on a
  date moving with it. A given rule and ending apply from the written
  series' first date, or, where the edit's `repeatFromOccurrence` is
  true, from the edited occurrence's moved date on: the series written
  makes from that date the dates they make for a series first on it, an
  ending after a count gaining the dates the rule makes before it, and a
  write whose series would not make that date, or whose ending on a date
  lies before it, is refused with an `ArgumentError` naming `edit`. The
  history lock's boundary bounds `thisAndFollowing` and `all`, the part
  before it kept under the series' id and so its occurrences under their
  ids, while the part from it takes
  the new series' id. Own changes move with the series' days, own times
  staying the instants agreed, and one with times on a date the changed
  series does not make becomes a plain entry. Each written occurrence,
  one the write stores that its origin's occurrence does not show alike,
  is checked
  under `CalendarSeriesRules`, its edit rules in the store's hours and its
  current time on the store's clock, over the store as the write leaves
  it, read through the store's own reads, a subclass's overrides of them
  included, with the occurrences of the series the write changes or
  removes left out, filing nothing in the store but the occurrences those
  reads file, as the in-memory store bullet states, the series the write
  replaces among them, and, in a caching store, reading through
  its source the days the check needs that the series bullet names: the
  first written, each starting
  through `CalendarSeriesRules.horizonDays`, 365 by default, from the
  later of today and the first written, and the first past the booking
  rules' last start, the earliest over their start limits' `notAfter`
  asked of no day, each read by its day as the last instant before its
  clock first reads the next, the first written and that one asked with
  no other entry and no reader where they start outside those days, so the
  check
  reads no day but those the checks of the occurrences it asks need; a
  part whose rule or series fields change
  writes every occurrence of its pattern. A delete asks the policy whether
  each occurrence it removes that the same horizon reaches may be deleted.
  A refusal is a `CalendarSeriesRefusedException` naming each refused
  occurrence's `CalendarOccurrenceCheck`, storing nothing of the write,
  while warnings
  come in `CalendarSeriesWrite.warnings`. A write completes with a
  `CalendarSeriesWrite` of each series it stores, changes or ends, and in
  its `removed` each series it removes whole, as held before it. Before
  it writes, a store answers `occurrenceEditOptions` of an edit and
  `occurrenceDeleteOptions` of a delete, synchronously, changing nothing
  beyond what the store's own reads do, as the series bullet states of a
  caching store over a series source, reading no source and asking no
  booking rule: the scopes under which
  its write is not refused before its check, whatever the scope asked,
  and for an edit whether a repeat stated from the occurrence on may
  change the rule, the days the write moves the series' dates by, and the
  series' repeat from the occurrence on, which a repeat field shows; null
  where it may hold no series or holds no live occurrence of the id, the
  caching store also where it holds no record of the series. Each
  computes through the write's own steps, reads no horizon and answers
  what the store takes once no write is in flight; by default it answers
  what the template's writes take, and a store whose series writes are
  its own overrides both. A store
  on the template gives a series it adds the next `series-<n>` that no
  held series has and no held entry's id names as an occurrence's, and an
  entry it detaches the next `entry-<n>` no held entry has, each counting
  up across the store's life, and a refused write takes no number.
- **Freshness.** `invalidate` and `refresh` take entries to have changed at
  their source, so the store answers those days anew.
- **The caching store** reads through a data source by days, a
  `CalendarDataSource` on the device's clock or a `CalendarZonedDataSource`
  on its zone's. A read over a `CalendarZonedDataSource` asks the store's
  days exactly, stated in one `CalendarZonedRead`, and its answers fail
  where a time is plain, as do a write's, and a put of one is taken as
  every day changed; the store over one answers `allowsDeviceZone` false
  and refuses a null zone in `prepareZone` too, whatever a subclass
  answers; and either constructor refuses a source of both clocks. A show
  and a retry also read the store's read-ahead, a count of days on each
  side of the shown range, in the same read, and the status follows the
  shown range alone. Where its data source answers availability, as a
  `CalendarAvailabilitySource` asked over the same device days as the
  entries or a `CalendarZonedAvailabilitySource` given the same
  `CalendarZonedRead`, each read sends every call and finishes with every
  answer or at the first failure, so each rule below holds for
  availability as the read's own. It holds each read's availability over
  the instants of the days the read fills, which no failure changes, and
  its availability is unknown, beside its unread days, exactly on the
  days it marks failed, which it visits with a null availability; a read
  day no failure marks answers from what it holds, as for its entries.
  Over a source that answers none, it reads and visits no availability.
  A read's
  answer is what the source stored on its days when the read was sent, and
  replaces what the store holds there, except what a later read, a write
  confirmed since or a change announced since told it: one clock orders
  reads and writes sent, writes confirmed and changes announced. An entry
  a read forgets that also lay on read days outside it leaves those days
  changed. A failed read leaves its unread days unread, so the next read
  that covers them reads them again, and marks failed each of them, and
  each of its read days changed since the read that last filled it, that
  no read a show, a retry or a refresh asked for since it was sent covers
  in flight, whether sent or taken over; the read a refresh waits on,
  whose failure fails the refresh, marks only its unread days. A mark ends
  only when a read fills the day, when a show, a retry or a refresh reads
  it, which each does with a read of its own though a read in flight
  covers the day, since that read may fail as the last one did, or at a
  zone change, which ends them all; a read the store sends in the
  background, such as a prefetch, ends a mark only by filling the day, and
  keeps no failed read from making one. The shown
  range's status follows from its days alone: ready once none is unread
  or marked, failed while one is marked, and loading otherwise, however
  many reads cover its unread days. A mark keeps the error of the failure
  that made it, which a later failure on the marked day does not replace,
  and the load error is the latest such error on the shown range's
  days. A retry ends the marks of the shown range's days, of its
  read-ahead's days and of the days it is given, and reads them again:
  the marked days with a read of its
  own, and the rest of their unread and changed days as a prefetch does,
  taking over a read in flight that covers the unread ones; as one read
  where the two spans to read overlap or touch. It notifies only where
  the status, the load error or the entries change, or a mark it ended
  stays ended, so a read that fails within the call and marks those days
  again notifies nothing.
  A day once read stays read, except that a zone change re-keys the read
  days to those earlier reads fully cover under the new zone, which it
  reads again; a changed day keeps showing what the
  store holds while it is read again in the background, at once where the
  shown range holds it and otherwise once a show or a prefetch covers it,
  and a day being changed does not change the load status until a read of
  it fails and marks it. A background
  read of the shown range's changed days runs from the first to the last
  of them that no read in flight covers; a shown day changed since the
  read covering it was sent is read once more when that read answers. A
  stream of `CalendarSourceChange`s, when given, is applied as it arrives:
  a put or a removal, of an entry or of a series, without a read, a change
  of days as an `invalidate`,
  and a change of all, a change of a kind it does not know, or an error on
  the stream, as an `invalidate` of every day; a `CalendarDaysChanged` or
  `CalendarAvailabilityDaysChanged` announced to a store over a zoned
  source is a change of every day, and a `CalendarZonedDaysChanged`, or
  where the store reads availability a
  `CalendarZonedAvailabilityDaysChanged`, is an `invalidate` of the
  store's days its days' instants on its zone touch, widened to the same
  dates, over either kind of source; a change of availability, of days or
  of all, is applied as a change of days or of all where the store reads
  availability, and ignored otherwise; its end ends the announcements and
  reads nothing. Where a change announced since a write
  was sent, or a read sent since, contradicts the write's answer, the store
  keeps what it holds, and the days of both entries, read or under a read
  in flight, are read again; the read's answer may arrive before the
  write's or after it. A read contradicts the answer where it answers the
  entry otherwise or answers a day the answer covers without the entry, and
  not where it removed the entry from days the answer does not cover,
  unless a change announced or a read sent since the write was sent set or
  removed the entry before that read. The write completes with its data
  source's answer all the same. A read sent later that removed an entry
  tells nothing of the days it did not cover, so an older read's answer of
  the entry stands, unless a read sent later filled a day the answered
  entry covers, which leaves it unstored and its days in the older read to
  read again, or a later read, a write confirmed or a change announced
  since the older read was sent set or removed the entry before that
  removal: that still supersedes the older read's answer, or, where it is a
  write's answer the older read is checked against, leaves the older read's
  entry unstored and its days to read again. A grid move or resize shows
  the requested entry, pending, until the data source answers; a delete and
  an update show the stored entry pending, as it is stored meanwhile; a
  create shows nothing until the entry is stored. As each call into it
  ends, the store reports stale the read days the call left changed, a
  zone change's excepted, which reads again every day it keeps, and the
  read days a show or a refresh's failed read leaves stale outside the
  shown range. `isStale` answers true for a read day outside the shown
  range that is changed, unmarked and under no read in flight, and false
  for every shown day, whose changed days the store reads again itself.
- **Series over a series source.** A caching store over a
  `CalendarZonedDataSource` that is also a `CalendarZonedSeriesSource` holds
  series: `allowsSeries` is true, and each read makes a third call,
  `readSeries`, given the same `CalendarZonedRead`, after the availability
  call where there is one and on the same terms, the read finishing with
  every answer or at the first failure. A read's series answer is its
  occurrences on its days, each answered as an entry keyed by the series' id
  and original date and filed as the read's entries are, applied per series
  id by the read's rules, a series the store heard of since the read's send
  taking that later value. The store keeps a record per series, its value,
  which supersedes the reads sent before what set it: a read, for each
  series it answers that makes an occurrence on its days, has a record or
  has an occurrence the index holds; a write's answer; or a put. Every
  occurrence the store holds is one of a series it holds a record of, which
  `storedSeries` answers. A read answering a series otherwise than `==` to
  the store's copy, or one the store does not hold, shows that value on
  every day it has read from the read's own call on; on each block of 32
  read days outside the read, the store works the value's occurrences out
  in the first later call reading that block, the value being owed there
  until then. A read costs the
  expansion of its own days, and where it opens days, of the opened runs
  holding its first or last day for the value each series owes there,
  whatever reads and writes are in flight, beside what its answer's
  comparisons with replaced values cost; each other block of 32 days costs,
  in the first later call reading it, the expansion of that block's days
  for the value each series owes there. A value a later read replaces puts
  no occurrence on a day after the replacement. A read or write sent before
  the replacement still finds, for each id it answers or writes that the
  store does not hold, what the replaced values set on it, at one
  occurrence lookup per replaced value and the expansion of each block of
  32 days that holds the id and that value had not worked out, or of every
  block it had not worked out where that lookup throws, each block expanded
  once per value. A zone change with a read or write in flight works out
  every owed value over the days it is owed on, and, with a write in
  flight, expands each value a later read replaced over every block of 32
  days it had not worked out. With no other read or write in flight, a
  removal ends the series' owed value without working any of its
  occurrences out; so does a put whose value differs from the record,
  where comparing the two throws nothing, and a series write's answer
  naming one series in all, answered or removed, where no detached entry
  it carries names an occurrence of that series, nothing announced or read
  since the write's send set or removed the series, no read sent since the
  later of that send and the record's setting filled a day, and, for an
  answered series, its value differs from the record and comparing the two
  throws nothing. None of them reports a throw of the value it ends. Where
  such a put is refused or such an answer fails its check, the value stays
  owed, its throw reported in the first call reading each of its blocks.
  Every other removal, put or answer, an answer naming two series or more
  among them, works the value out first. A read dropping a series as out of
  date first works out the value still owed over the days it is owed on,
  whose occurrences' days are among those the drop reads again.
  A zone change with no read or write in flight works out none of the
  values reads left owed, where the new zone keeps whole-minute offsets and
  skips no date whole from two days and the values' longest length before
  each run of days the store holds open to as long after it, and over the times
  of each of their own changes meeting those spans, and can hold every
  entry the store holds; otherwise it first works every owed value out, so
  it is refused exactly where the new zone cannot hold an entry that
  leaves held. A value it does not work out stays owed over the days its
  instants lie on, until a call reads them, a read answering the series
  otherwise replaces it, or a later zone change works it out; its throw is
  reported once, in the call that works its block out, and its days are
  not taken as changed. Every call reading a series' occurrences, among
  them a booked read, a lookup by id, the options queries, a conflict
  report, the slot search and a series write's check, first works out
  those it reads, and changes nothing else a
  host reads but as follows: a throw of an expansion over days outside the
  read is reported through `FlutterError.reportError` within the call that
  works out their block, once per block, and those days are taken as
  changed, and so read again, from a call of the store's own right after it,
  a shown one at once. The store reports none over days it never expands the
  value over: a value a read withholds or whose read fails, over the read
  days outside it that no later read filled, and a value a later read
  replaces, whether or not a read or write sent before the replacement is
  in flight, over the blocks no call worked out before the replacement,
  whose days it neither takes as changed, reports stale nor reads again. A
  value is tested over the days reads sent after it filled: where it makes
  a live occurrence on such a
  day, the value is out of date, and so is any record. A read leaving out a
  series whose record makes a live occurrence on a day it fills shows that
  record out of date, tested over the entries held on the days it fills,
  then by expanding the record over the days it opens, a throw there
  reported; a read failing its answer's check tests no record. A read
  leaving a value owed notifies once, though its days' occurrences equal the
  held ones. A record shown out of date is dropped with every occurrence of
  its series, forgotten on every day, and the read days it lay on are read
  again, a series write reading them before it checks over them; a drop
  counts as a change of the read, which notifies. A `CalendarSeriesPut` and
  a `CalendarSeriesRemoved` are applied without a read and supersede what a
  read sent before them answers of the series, a put of a series naming no
  zone, holding a plain own time or whose expansion throws storing nothing
  and taken as every entry changed, as is an entry put or removal naming an
  occurrence; a store over no series source ignores both.
  The series writes over such a store lock the
  series they name by its id, a `createSeries` with a given id locking
  that id, from the call to the end, refusing at its call a write on
  another occurrence of a locked series, and a create of a series under a
  locked id, with a `CalendarWritePendingException` of the id the lock
  names, the occurrence the write names or the created series' id, and
  mark that occurrence pending through the index. Each
  waits for the writes in flight at its call to end; where the store holds
  no record of the named occurrence's series it reads the days from two
  before the key's date to two after that a drop or a withheld value
  emptied since their fill, and the key's date's own day where unread,
  one read per run, and once they answer refuses it with a
  `CalendarOccurrenceMissingException` where the series is still not held
  or makes no live occurrence of that date. After every wait the call's
  refusals of an id and of a history lock run again, and the edit is
  computed again from the records the store then holds, its provisional
  ids picked anew. Its check then reads through the store each day it needs
  on which what it asks is unknown to the store: an unread day, one a drop
  emptied since its last fill, and, where the check visits the store's
  availability over it and the store reads availability, one marked
  `readFailed`; each once at most, one read per run of consecutive days,
  taking over the earliest read in flight that covers the run and fills
  each of its days, a run counting as read once the read for it answers,
  and no other day that read covers. Every other day, a changed one
  included, is checked over the store's copy. Where the series source
  declares a `rollingHorizonDays`, which the store reads once at
  construction, refusing a negative one with an `ArgumentError` naming
  `dataSource`, the check asks an occurrence starting on the store's
  clock after that many days past its today under the rules less their
  booking rules answering `appliesPastRollingHorizon` false, a booking
  window among them, and the first occurrence past the booking rules' last
  start only where it starts by then. The write then sends one
  `writeSeries` at its own clock, a series it adds with no id and its
  detached entries with none, every time a `TZDateTime` of the store's
  zone, and decides the answer per series: one a change announced or a
  read sent since contradicts keeps the record, which still supersedes
  the reads sent before what set it,
  with the days of both values read again; any other is recorded at a new
  tick and its occurrences stored, the shown range's changed days read
  once after the whole answer. A source's refusal fails the write in the
  store's form, its times in the store's zone and an occurrence of the
  series the write adds keyed by a provisional `series-<n>` id picked as
  the refusal arrives, one no record, held entry or tracked id then has;
  one at a plain time fails it with an `ArgumentError` naming `start`
  or `end`. An answer of another count of series, a changed sent id, a
  series with no id or two of one id, other removed series or detached
  entries than sent, a series naming no zone, a plain own time or a series
  whose expansion throws fails the write, storing nothing of it. A
  `create`, `update`, `requestMove` or `requestDelete` is routed by its id
  alone: one whose id has an occurrence's form and names no plain entry
  the store holds writes that occurrence alone, as the in-memory store's
  occurrence writes do, refused first, at its call, with a
  `CalendarWritePendingException` of the id the lock names where a write
  in flight locks its series, through one `writeSeries` of its series sent with
  no check and its answer decided as a series write's, locking the series
  and marking the occurrence pending as a series write does, a move
  showing its requested entry; where the store holds no record of the
  series it first reads the days around the key's date that a series
  write reads, and refuses it with a `CalendarOccurrenceMissingException`
  where the series is still not held or, but for a create, makes no live
  occurrence of the key. A series write whose sent edit adds a series
  with no id is an adding write from its send to its end, and each record
  keeps the clock at which the store took it where it held none, which no
  later read, put or answer of the series changes; before it sends, a
  write of one occurrence waits on the adding write in flight sent before
  its series' record was taken, which may have added that series, then
  runs its refusals again over the record then held, waiting or reading
  again as they find, its edit computed from that record against the
  occurrence it first found, so one of a series held before that send
  goes out at once. An update or a move keeping the start, the end
  and the kind of the occurrence as the store shows it passes the hours,
  and each completes with the occurrence of the key's date in the
  answered series. Any other write goes to the entries source, its entry
  sent and stored without an occurrence key. A zone
  change keeps the records, carries to the re-keyed days which of them a
  drop or a withheld value emptied since their fill,
  and reads the occurrences again with the days; a zone change or
  `dispose` fails a write of a series that is waiting with a
  `StateError`.
- **Booked reads.** Both stores answer `visitBooked` from their index,
  which files each resource's entries per open day beside the day lists,
  and its pending entries beside the pending list, so a read examines only
  the entries of the resources it is given, on the days it reads, but
  where the series bullet states a derivation; and
  `visitEntries` from the same index's day lists and pending list,
  examining every entry of the days it reads, an entry filed under several
  of them visited once; the in-memory store holding a series visits its
  filed occurrences, filed the same way, beside its entries. A read
  examines each filing once: on the first open day of its range holding
  filings, every one there, and on each later day only those whose
  earliest open day it is. So an entry over many of the days read costs
  one examination, and the read visits in the order of those filings; no
  list of refusals or overlaps keeps that order, as `scheduling-policy.md`
  states of theirs. The caching store's index opens a read's days at the
  cost of the entries covering them and one lookup per span level, each a
  size of the aligned blocks of days it holds every entry in, not of every
  entry it holds.
- **Slot search.** `CalendarSlotSearch` answers a query for the first free
  slots of a length, booking one of the query's resources or none, on its
  days; a host's own extends it in a `final` or `base` class, and
  `CalendarStoreSlotSearch` is the default over a reader and the edit
  rules. A searched slot is a free range of the query's length, one the
  rules admit and no entry it is tested against shares, as
  `CalendarEditRules.firstSlot` looks for one first, so a time the policy
  only lets a create share with an entry is not free; it starts on the
  grid of the `slotMinutes` the search steps by, the rules' or the query's:
  not the timed grid's slot of the calendar's vocabulary. The default searches
  each day from the later of the query's first day and today, each
  resource in the windows its availability rules admit, those of a
  `fromReader` rule within the availability the reader holds, and its
  booking windows bound, each read from the start limits of one slot walk
  of the edit rules per resource and day, through which it tests that
  day's slots, so it reads that resource's day of bookings once, and
  answers the slots in the order of their starts, ties in the query's
  resource order. It reads in rounds through the reader's
  own members, and only the days its answer needs: each round searches the
  read days from its first day up to the first it cannot, and where they
  hold fewer slots than the query's count, prefetches from that day over a
  run of days that doubles at each such read, a week at first, and waits
  on it; it prefetches the unread days the booking rules' ranges hold and
  waits on them too, runs again after each wait or a zone change, answers
  a stale day it searches over the entries the reader holds while its
  `prefetch` reads it again, and fails at once, sending no read, where a
  day it needs is `readFailed`, read or unread, with the error of the
  earliest such day's mark, until a `retry`, a `show` or a `refresh` reads
  it again; a failed day after the last its answer needs fails nothing.
  It changes no mark.
- **Conflict report.** `CalendarConflictReport` answers a
  `CalendarConflictQuery`, a range of civil days on the reader's clock and
  whether it asks the plain entries beside the occurrences, synchronously
  with a `CalendarEntryConflict` of each entry it reports, the entry and
  its problems; a host's own extends it in a `final` or `base` class, and
  `CalendarStoreConflictReport` is the default over any reader and a
  policy, whose overlap answers and booking rules it reads once, when made,
  and joins as the edit rules do, the overlap rule first. Worked out when
  asked and changing nothing beyond what its reader's own reads do, a
  caching store's doing what the series bullet states, it asks each timed
  entry `entriesBetween` shows over the query's days, an occurrence always
  and a plain entry where the query says so, with a part in a day of them
  the reader has read, as shown, a pending move's requested entry in place
  of its stored one, of
  those rules through the reader as a change keeping its own times and
  resources, its own id left out of the reads, at the time its clock gives,
  read once per call. It answers each entry with a refusal, in the reader's
  order, its problems in the rules' order, a rule whose range holds a day
  the reader has not read refusing it as `CalendarScheduleUnreadDays`; so
  under the per-resource policy an entry on no resource reports no
  overlap, and under `NoOverlapsPolicy` every timed entry sharing its time
  is named, whatever the resources. It answers none where the policy holds
  no booking rule and allows overlaps, and for a last day before the first,
  and a rule's throw goes through.
- **The in-memory store** holds the entries the host gives it, and is
  always loaded. It applies each write within the call, so none is
  pending. It is its entries' source, so `invalidate` and `refresh` do
  nothing, and it reports no stale day: its `isStale` is false. It holds
  no availability. It holds series beside its entries, given to its
  constructor or its `series` setter, a series naming no zone held as
  naming the store's zone where the store has one, and each series keeping
  its clock across the store's zone changes. It answers each occurrence as
  an entry, filed by blocks of 32 days as its reads reach them into an
  index beside its entries', and a store holding no series answers every
  read from its entries' index alone. A booked read files, over its days'
  blocks, only the series whose occurrences may book one of its resources,
  by their own resources or an own change's, and every other read every
  held series. So a booked read neither expands nor throws for a series
  booking none of its resources, and its visits take the occurrences in
  the order the store filed them, which the reads before it set. It keeps
  what each read files, a series write's check's reads included, so a
  write leaves filed, over the blocks of its horizon, the held series
  booking the resources its check reads, every held series where a rule
  reads every entry, and an update also expands over them the series it
  replaces. Its
  `entries` never answer an
  occurrence, and its constructor and both setters refuse an entry whose
  id names an occurrence of a held series. `create`, `update`,
  `requestMove` and `requestDelete` of an occurrence's entry apply to that
  occurrence alone, recording its own changes, the fields in which the
  entry written differs from the occurrence shown, or its cancellation; a
  `create` of a cancelled occurrence restores it. `onSeriesChanged`
  reports each change of a held series, an occurrence write's included,
  and `onChanged` each write of an entry the store holds as an entry, so
  each reports what the store's `series` and `entries` take back. Every
  day of it is read, so its `occurrenceConflictsBetween`, and a conflict
  report over it, report over every day of their range, its own
  `entriesBetween` filing the blocks they reach as any read does.
