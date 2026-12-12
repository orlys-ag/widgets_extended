---
paths:
  - "lib/scheduling/dates/*.dart"
  - "lib/scheduling/dates/**/*.dart"
---

# scheduling architecture: dates

The contract of the dates layer. The layer's imports are in `scheduling.md`'s table, and the conventions every layer follows in `scheduling.md` and `shared-calendar-conventions.md`.

- **Civil dates.** A date is a `DateTime` at local midnight, or the first
  instant a zone's clock reads that date, compared by its year, month and
  day. A day step builds the date from the stepped day; a day number counts
  the days from the epoch to the UTC date of the same year, month and day,
  so each civil day has one number whatever its length.
- **Values.** Month grids (`CalendarMonthGrid`), weekday sets (the first
  weekday and the weekdays shown, in order) and day hours (a stretch of
  minutes of one day: the minutes a calendar shows and schedules in, or a
  stretch of an availability) are immutable values, and
  `CalendarHourLabelFormat` names the clock a time of day is written on.
- **Availability.** `CalendarAvailability` is weekly hours
  (`CalendarWeeklyHours`, the stretches of each weekday, sorted and
  joined), joined on each date with the stretches of its repeating hours
  (`CalendarRepeatingHours`, a recurrence rule, a first date it makes, an
  ending and stretches) whose rule makes the date within its ending, a set
  whose order plays no part, with dated exceptions (`CalendarDatedHours`)
  folded over that union in the order given. A read of a date's hours
  asks each repeating entry's rule at most one `firstDayFrom` and never a
  count: an ending after a count is resolved to its last date when the
  entry is built, by a search over the rule's `countBefore`; and a date at
  most one entry makes answers a list held since the availability's build,
  so such a read builds none. Its wall minutes and civil dates are on
  the clock of the zone it names, the store's where it names none, and it
  is read instant by instant: an instant is available where its wall time
  on that clock lies in a stretch of the date the clock reads there, so a
  stretch's bound the clock skips has no instant and a wall time the clock
  reads twice is available in both passes.
- **Recurrence rules.** A rule is a pattern of civil dates on day numbers,
  with no clock, so it makes the same dates on every clock.
  `CalendarRecurrenceRule.firstDayFrom` answers the first date on or after
  a day that the rule makes for a series first on a given day, null where
  it makes none, and `shiftedBy` the rule making each of its dates moved
  by a number of days, null by default and where no rule of the kind does.
  `countBefore` answers how many dates it makes from the first date up to
  a day, that day excluded: by default a walk of `firstDayFrom`, which
  throws a `StateError` naming the rule where it answers a day before the
  one asked; the daily and weekly kinds count by arithmetic, and the
  monthly, monthly weekday and yearly kinds over their candidate months or
  years, examining at most one repeat of them, a Gregorian cycle's.
  The five kinds make every n days (`CalendarDailyRecurrence`), chosen
  weekdays every n weeks counted from the week start of their weekday set
  (`CalendarWeeklyRecurrence`), a day of the month every n months
  (`CalendarMonthlyRecurrence`), the nth or nth-from-last weekday every n
  months (`CalendarMonthlyWeekdayRecurrence`) and a month and day every n
  years (`CalendarYearlyRecurrence`); a date a month or a year lacks, such
  as the 31st, a fifth weekday or February 29, makes no date. A series'
  `CalendarRecurrenceEnd` is never, on an inclusive date, or after a count
  of every date the rule makes, cancelled ones included.
- **Placement.** A series' start wall minute is read at its first pass
  where its clock repeats it, and later by the gap's length where its
  clock skips it; its end is the placed start's wall minute plus the
  series' wall length, read by the same two rules, except that an end at
  the end of a repeated stretch ends the stretch's first pass.
- **Helpers.** `CalendarDates` offers the layer's helpers as static members
  that hold their bodies. A helper the barrel does not offer is internal: a
  top-level declaration the barrel does not show, or a private static of
  `CalendarDates`.
- **Clocks.** A time is read on the clock it chooses, a `TZDateTime`'s
  zone's or, for a plain local time, the device's, or on the clock of a
  zone a helper is given, which reads any time's instant. A plain UTC
  `DateTime` names no clock: each helper that reads the offsets of the
  clock a time chooses throws an `ArgumentError` naming it, in every build.
  A helper that reads only a date's year, month and day, such as
  `dayNumber`, reads no clock.
