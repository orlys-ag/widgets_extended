---
paths:
  - "lib/scheduling/entries/*.dart"
  - "lib/scheduling/entries/**/*.dart"
---

# scheduling architecture: entries

The contract of `CalendarEntry<T>`, `CalendarResource`, `CalendarCreateRange`, `CalendarSchedule` and the data-source contract. The layer's imports are in `scheduling.md`'s table, and the conventions every layer follows in `scheduling.md` and `shared-calendar-conventions.md`.

- **`CalendarEntry<T>`** is immutable: an id, its start and end, whether
  it is all-day, a title, a colour, a payload of the host's type `T`, and
  the `resources` it is booked on, an unmodifiable set, empty by default,
  compared as a set; its constructor throws an `ArgumentError` for a time
  it does not take, in every build. An id names one entry in a store.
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
- **The data-source contract**: asynchronous reads of the entries covering a
  range of days, and writes that create, replace or delete one entry. A read
  or write completes with what it stored, or fails with an error. Beside
  it, a source may implement `CalendarAvailabilitySource`, a separate
  interface: `readAvailability` answers a `CalendarSourceAvailability` of
  each resource's `CalendarAvailability` and the calendar's, as they hold
  at every instant of the device days it is asked for, each keeping the
  zone it names, or naming none and read on the store's clock; one naming
  none holds the dated exceptions of the asked dates by year, month and
  day.
- **The zoned data-source contract**: `CalendarZonedDataSource`, and
  beside it `CalendarZonedAvailabilitySource`, the counterparts of the
  device-clock interfaces on the clock of a named zone, extending neither.
  A read is asked for the days of the store's zone, stated in one
  `CalendarZonedRead` of that zone, the first and last dates' day starts
  and the day start after the last, which both calls are given: it answers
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
- **Source changes**: a `CalendarSourceChange` is a change the source
  announces, an entry put or removed, a range of days changed, every entry
  changed, the availability of a range of days changed
  (`CalendarAvailabilityDaysChanged`) or of every day
  (`CalendarAvailabilityChanged`), which a store whose source answers no
  availability ignores, or a kind of the host's own, which a store that
  does not know it takes as every entry changed. A stream of them delivers
  them in the order the source made them, with an every-entry change after
  any stretch in which it may have missed one. Its end means the source
  announces nothing more, so a source whose changes go on keeps it open
  across a lost connection. The stream is separate from the data source,
  so a source without one still serves.
