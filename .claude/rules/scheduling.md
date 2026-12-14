---
paths:
  - "lib/scheduling/*.dart"
  - "lib/scheduling/**/*.dart"
  - "test/scheduling/*.dart"
  - "test/scheduling/**/*.dart"
---

# scheduling architecture

Normative for `lib/scheduling/`, the scheduling module: the experimental scheduling core the calendar builds on. This rule holds the module's layers and its own conventions; the conventions it shares with the calendar are in `shared-calendar-conventions.md`, and each layer's contract is in the rule that names its directory:

| Layer | Directory | Rule | Imports | Holds |
|---|---|---|---|---|
| Dates | `lib/scheduling/dates/` | `scheduling-dates.md` | Of Flutter, only `package:flutter/foundation.dart`; of packages, `calendar_dates.dart` alone imports `package:timezone/timezone.dart` and re-exports its `Location` and `TZDateTime` to the layers above; of the module, nothing outside this layer | `CalendarDates`, day numbers, wall minutes, month grids, weekday sets, day hours, the hour label format, availability: `CalendarAvailability`, its `CalendarWeeklyHours`, its `CalendarRepeatingHours` on a recurrence rule and its `CalendarDatedHours` exceptions, recurrence rules, which count the dates they make before a day (`countBefore`), and their endings, and the placement of a series' occurrences on a clock |
| Entries | `lib/scheduling/entries/` | `scheduling-entries.md` | `dart:ui` for `Color`, and of Flutter only `package:flutter/foundation.dart` | `CalendarEntry<T>`, the `CalendarResource`s it is booked on, `CalendarCreateRange`, `CalendarSchedule`, the series `CalendarSeries<T>` with its occurrences' keys and their own changes, and the data-source contract with the availability source beside it, on the device's clock, and their zoned counterparts, `CalendarZonedDataSource` and `CalendarZonedAvailabilitySource`, on a named zone's, with the series source `CalendarZonedSeriesSource` beside the zoned data source |
| Policy | `lib/scheduling/policy/` | `scheduling-policy.md` | Of Flutter, only `package:flutter/foundation.dart` | The overlap rule and its booking rule `CalendarOverlapRule`, the per-resource conflict policy `NoResourceOverlapsPolicy`, the history lock, `CalendarEditPolicy`, the booking rules on `CalendarBookingRule` with their `CalendarScheduleWarning`s and the `CalendarStartLimits` they put on a `CalendarStartAsk`'s starts, among them the availability rule `CalendarAvailabilityRule` and the notice-and-horizon rule `CalendarBookingWindowRule`, `CalendarEditRules`, the schedule check |
| Store | `lib/scheduling/store/` | `scheduling-store.md` | Of Flutter, only `package:flutter/foundation.dart` | `CalendarEntryReader`, `CalendarStore` and its two stores, the caching store's series over a series source, the series writes by scope and their check, the slot search `CalendarSlotSearch`, and the conflict report `CalendarConflictReport` with its default over any reader, `CalendarStoreConflictReport`, to which the stores' `occurrenceConflictsBetween` forwards |

## Conventions of the module

- **Imports run up the table.** A layer's files import the module's files
  only from their own layer and the layers above it in the table, by
  relative paths, and nothing under `lib/calendar/`, `lib/board/`,
  `lib/sliver_tree/` or `lib/sectioned_sliver_list/`, nor
  `lib/widgets_extended.dart`.
- **No user-facing words.** The module holds no user-facing words: a
  `toString` or an error message is for developers, and a module that
  builds on it owns its localizations.
- **One barrel.** `lib/scheduling/scheduling.dart` is the module's public
  surface and exports through explicit `show` clauses; anything it does not
  show is internal, whatever its name. A static member it offers holds its
  body rather than forwarding to a top-level function.
- **The public API grows only by additions,** made as
  `shared-calendar-conventions.md` states. Each class the barrel shows says
  how a host builds on it: `CalendarEntryReader`, `CalendarStore`, its two
  stores, `CalendarEditPolicy`, `CalendarScheduleProblem`,
  `CalendarStoreException`, `CalendarSourceChange`, `CalendarResource`,
  `CalendarBookingReader`, `CalendarBookingRule`,
  `CalendarScheduleWarning`, `CalendarDatedHours`, `CalendarSlotSearch`,
  `CalendarConflictReport`, `CalendarRecurrenceRule` and the mixin
  `CalendarSeriesTemplate`, which a host's store mixes in, are `base`,
  `CalendarDataSource`, `CalendarAvailabilitySource`,
  `CalendarZonedDataSource`, `CalendarZonedAvailabilitySource` and
  `CalendarZonedSeriesSource` are `interface`s, and every other class is
  `final` or `sealed`, among them
  the recurrence kinds `CalendarDailyRecurrence`,
  `CalendarWeeklyRecurrence`, `CalendarMonthlyRecurrence`,
  `CalendarMonthlyWeekdayRecurrence` and `CalendarYearlyRecurrence`,
  `CalendarRecurrenceEnd`, `CalendarOccurrenceKey`,
  `CalendarOccurrenceChange` and `CalendarSeries`, and the series writes'
  `CalendarSeriesRules`, `CalendarOccurrenceEdit`,
  `CalendarOccurrenceDelete`, `CalendarOccurrenceCheck`,
  `CalendarSeriesWrite`, `CalendarSeriesEdit`,
  `CalendarSeriesRefusedException` and the answers of a store's options
  query, `CalendarOccurrenceEditOptions` and
  `CalendarOccurrenceDeleteOptions`, the series source's
  `CalendarZonedSeriesSourceWrite`, `CalendarSeriesPut` and
  `CalendarSeriesRemoved`, `CalendarOccurrenceMissingException`, and the
  availability's repeating hours `CalendarRepeatingHours`, which are
  `final`. A
  vocabulary that will grow, such as item kinds, refusal reasons, resource
  kinds, dated exceptions to an availability's hours or recurrence rules,
  is a class hierarchy later code extends, never an enum or a sealed
  class, which can never gain a value or a subtype. A new ability of a data
  source is a new interface. Package timezone's `Location` is the one foreign
  type on the public surface: a store's zone, an availability's zone, a
  series' zone, a booking window's zone, the zone
  `CalendarEntry.onClockOf` takes an entry to, the
  `zone` parameter of each `CalendarDates` helper and `CalendarSchedule`
  method that takes one, the zone of a `CalendarZonedRead` and of the two
  zoned change kinds, `CalendarZonedDaysChanged` and
  `CalendarZonedAvailabilityDaysChanged`, and the zones
  `CalendarDates.loadedZones` lists. The barrel shows it, from
  `dates/calendar_dates.dart`, and nothing else of package timezone, so a
  host names a zone without importing `package:timezone`, and still loads
  the zone data itself. A store or helper given a zone answers its times as
  `TZDateTime`s, typed `DateTime`; an availability given a zone reads its
  hours on that zone's clock and answers on the clock of the day or the
  times it is given.
- **The core's tests run on the core alone.** No file under
  `test/scheduling/dates/`, `entries/`, `policy/` or `store/`, nor
  `test/scheduling/dst_days.dart`, `test/scheduling/zones.dart` or
  `test/scheduling/class_source.dart`,
  imports anything of `lib/calendar/`, the package barrel, `lib/board/`,
  `lib/sliver_tree/`, `lib/sectioned_sliver_list/` or a file under
  `test/calendar/`.
- **Code enters the module** only once it follows these conventions and
  `shared-calendar-conventions.md`'s rule on the demo's data code.
