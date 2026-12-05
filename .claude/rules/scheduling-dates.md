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
  joined) with dated exceptions (`CalendarDatedHours`) folded over a
  date's hours in the order given. Its wall minutes and civil dates are on
  the clock of the zone it names, the store's where it names none, and it
  is read instant by instant: an instant is available where its wall time
  on that clock lies in a stretch of the date the clock reads there, so a
  stretch's bound the clock skips has no instant and a wall time the clock
  reads twice is available in both passes.
- **Helpers.** `CalendarDates` offers the layer's helpers as static members
  that hold their bodies. A helper the barrel does not offer is internal: a
  top-level declaration the barrel does not show, or a private static of
  `CalendarDates`.
