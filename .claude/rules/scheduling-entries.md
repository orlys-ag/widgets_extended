---
paths:
  - "lib/scheduling/entries/*.dart"
  - "lib/scheduling/entries/**/*.dart"
---

# scheduling architecture: entries

The contract of `CalendarEntry<T>`, `CalendarResource`, `CalendarCreateRange`, `CalendarSchedule`, `CalendarSeries<T>` with its occurrences' keys and changes, and the data-source contract. The layer's imports are in `scheduling.md`'s table, and the conventions every layer follows in `scheduling.md` and `shared-calendar-conventions.md`.

- **`CalendarEntry<T>`** is immutable: an id, its start and end, whether
  it is all-day, a title, a colour, a payload of the host's type `T`, and
  the `resources` it is booked on, an unmodifiable set, empty by default,
  compared as a set, and `occurrenceKey`, the key of the occurrence of a
  series it is, null for an entry that is no occurrence; its constructor
  throws an `ArgumentError` for a time it does not take, in every build.
  An id names one entry in a store.
- **`CalendarResource`** is what an entry is booked on, such as a stylist
  or a room: a kind a host declares as its own subclass, and an id. Two
  resources are equal where their runtime types and ids are, an `==` and a
  `hashCode` a subclass does not override, so two kinds may share an id.
- **`CalendarCreateRange`** is the range of time a create gesture picks,
  all-day or timed; its constructor throws an `ArgumentError`, in every
  build, naming the first of `CalendarEntry`'s time rules its times break,
  in `CalendarEntry`'s order, so an entry of its times constructs.
- **`CalendarSchedule`** is the immutable schedule a form edits: civil
  days and wall minutes, so it holds a time a clock skips, which its
  `timesOn` reports as null instead of moving it. A new start time or
  length keeps its `lengthMinutes`, the elapsed minutes between the
  schedule's instants, and a new start day keeps both wall times.
- **`CalendarSeries<T>`** repeats an entry on a recurrence rule: its first
  occurrence as a first date, a start wall minute and a wall length on
  its zone's clock, or the device's where it names none, a rule, an
  ending, the entry's fields, its cancelled dates and its own changes. An
  occurrence is a series' instance on one civil date, set apart from a
  pass, one reading of a wall time its clock repeats, which the shown
  names `CalendarDates.isLaterOccurrence`,
  `CalendarEarliestStart.occurrence` and the edit rules' `occurrence`
  parameter keep meaning. Its expansion of a range of civil dates costs
  the dates its rule makes in the range and a look-back of the days an
  occurrence spans, not every date since its first, and a count's last
  date is walked once, when a series of a new rule, first date or ending
  is built, counting every date the rule makes, cancelled ones included.
  Its `countBefore` answers the dates it makes before a date through the
  rule's `countBefore`, within its ending, asking the rule nothing past a
  count's last date.
  `CalendarOccurrenceKey` is an occurrence's series id and original date,
  whose `entryId`, `"<seriesId>@<yyyy-mm-dd>"`, written and read back from
  the date's day number with no clock, is its entry's id, and
  `CalendarOccurrenceChange` the fields changed on one occurrence alone,
  each null where it takes the series'. An entry written to an occurrence
  is compared with the occurrence shown field by field: the times as
  instants where either carries a zone, with their kind; the title and
  the colour by `==`; the resources as a set; and the payload by
  `identical`, then by its own `==`.
- **The data-source contract**: asynchronous reads of the entries covering a
  range of days, and writes that create, replace or delete one entry. A read
  or write completes with what it stored, or fails with an error. Beside
  it, a source may implement `CalendarAvailabilitySource`, a separate
  interface: `readAvailability` answers a `CalendarSourceAvailability` of
  each resource's `CalendarAvailability` and the calendar's, as they hold
  at every instant of the device days it is asked for, each keeping the
  zone it names, or naming none and read on the store's clock; one naming
  none holds the dated exceptions of the asked dates by year, month and
  day; and each `CalendarRepeatingHours` an availability holds is
  answered whole, with its first date and its ending, wherever those lie
  against the asked days.
- **The zoned data-source contract**: `CalendarZonedDataSource`, and
  beside it `CalendarZonedAvailabilitySource`, the counterparts of the
  device-clock interfaces on the clock of a named zone, extending neither.
  A read is asked for the days of the store's zone, stated in one
  `CalendarZonedRead` of that zone, the first and last dates' day starts
  and the day start after the last, which every call of a read is given:
  it answers
  the timed entries by their instants from the first day start to that
  end, and the all-day ones by their dates. Times pass as `TZDateTime`s
  both ways: a write takes the entry in `TZDateTime`s of the store's zone,
  and every time the source answers is a `TZDateTime` of any zone, taken
  at its instant, an all-day entry on its dates; a plain `DateTime` fails
  the call it answers. Its changes of days are `CalendarZonedDaysChanged`
  and `CalendarZonedAvailabilityDaysChanged`, each naming its zone, which a
  store over either kind of source maps to the days of its own clock that
  their instants touch, widened to hold their dates; a store over a zoned
  source takes a device-day change as every day changed.
- **The series source contract**: `CalendarZonedSeriesSource`, an
  interface extending nothing, which a source that stores series
  implements on the object that is its `CalendarZonedDataSource`. Its
  `readSeries`, given a `CalendarZonedRead`, answers every series making a
  live occurrence with any part in the read's instants, an all-day one by
  its dates, as it stored them when the read was sent, each whole, once,
  with its id; it may answer others. Its `writeSeries` stores one
  `CalendarZonedSeriesSourceWrite` whole or nothing: the series the write
  stores, changes or ends, whole, one it adds with a null id; the series
  it removes whole, as held; and the entries it detaches from their
  series, each with a null id. It answers a write of the same kind, its
  series in the order sent, each with its id, a sent id kept and one it
  adds given an id it never gave a series before, a removed one included;
  its removed the sent ids; and its detached entries in the order sent,
  each with the id it gives. It refuses by failing with
  a `CalendarSeriesRefusedException` of the occurrences that conflict, in
  date order, their times `TZDateTime`s of any zone, an occurrence of a
  series the write sends with no id keyed by a series id it chooses that
  no series of the write has. Its `rollingHorizonDays` tells how it books:
  each occurrence as it comes within that many civil days after today on
  the clock of the store writing through it, 0 or more, or null where it
  books every occurrence when the series is stored. A
  `CachingCalendarStore.zoned` over the zoned data source that also
  implements it asks `readSeries` in the same read as the entries, given the
  same `CalendarZonedRead`, a failure of any call failing the read, and
  writes its series writes through `writeSeries`; a read answering each
  series `==` to the store's copy costs the expansion of its own days, and
  one answering a series otherwise, as each read does of a source whose
  payload type or host rule kind has no value equality, costs what
  `scheduling-store.md`'s series bullet states of it.
  Times pass on named clocks only: every series it answers or announces
  names a zone, its own changes' times are `TZDateTime`s taken at their
  instants, and every time a write sends is a `TZDateTime` of the store's
  zone; a series' civil dates are the plain dates `CalendarSeries` holds,
  read by year, month and day.
- **Source changes**: a `CalendarSourceChange` is a change the source
  announces, an entry put or removed, a series put whole or removed by its
  id (`CalendarSeriesPut`, `CalendarSeriesRemoved`), a range of days
  changed, every entry changed, the availability of a range of days changed
  (`CalendarAvailabilityDaysChanged`) or of every day
  (`CalendarAvailabilityChanged`), which a store whose source answers no
  availability ignores, or a kind of the host's own, which a store that
  does not know it takes as every entry changed; a store over no series
  source ignores the series kinds. A stream of them delivers
  them in the order the source made them, with an every-entry change after
  any stretch in which it may have missed one. Its end means the source
  announces nothing more, so a source whose changes go on keeps it open
  across a lost connection. The stream is separate from the data source,
  so a source without one still serves.
