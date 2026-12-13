---
paths:
  - "lib/calendar/views/*.dart"
  - "lib/calendar/views/**/*.dart"
---

# calendar architecture: views

The contract of the four views and their parts. The conventions every layer follows are in `calendar.md` and `shared-calendar-conventions.md`.

- **Imports**: of Flutter, `package:flutter/widgets.dart` and the libraries
  below it; the scheduling module, through
  `lib/scheduling/scheduling.dart`; and the board and sliver_tree modules.
- **Reads.** A view reads entries only through a `CalendarEntryReader`,
  a store or a reader of its owner's own, every colour, text style, motion
  and icon from `CalendarTheme`, and every word from
  `CalendarLocalizations`. It builds entry content and the loading and
  failure states through the presentation layer's builders, and takes its
  edit limits from the scheduling module's `CalendarEditPolicy` and
  `CalendarEditRules`. A view tests overlaps itself, so it asks the booking
  rules beside the overlap rule alone: it reads
  `CalendarEditRules.otherBookingRules`, never `bookingRules`, and passes
  `withOverlapRule: false` to `admitsBooking` and `bookingAnswerOf`.
- **Reader calls.** A view calls a reader method that can notify, such as
  `prefetch` or `retry`, from a gesture or after the frame, never during
  build or layout. A view asks its reader for the days it shows only after
  the frame; the timed grid and the month board ask after the frame that
  brings them those days, a new reader or a new zone, and judge their
  loading and failure states from those days alone. A view that asks for
  its days reads again the stale days it shows after the frame that
  reports them.
- **Writes.** A view writes nothing: it reports each write as a request
  through a callback.
- **No UI of its own.** A view opens no route, dialog or form: it reports a
  tap on an entry, a create range, a move or resize request, and edit and
  delete requests through callbacks. A create the edit rules refuse is
  reported as a refusal (`CalendarCreateRefusal`), never as a create.
- **Standalone.** A view takes what it reads through its constructor and the
  inherited theme and localizations, never from the composition layer's
  state, so each view can be exposed on its own.
