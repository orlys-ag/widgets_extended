---
paths:
  - "lib/calendar_kit/*.dart"
  - "lib/calendar_kit/**/*.dart"
  - "test/calendar_kit/*.dart"
  - "test/calendar_kit/**/*.dart"
---

# calendar kit architecture

Normative for `lib/calendar_kit/`, the calendar kit: the parts an app builds a calendar screen from around `CalendarView`, generic over the entry payload `T`, on the calendar and scheduling modules. This rule holds the kit's layers and its own conventions, those it shares with the scheduling and calendar modules being in `shared-calendar-conventions.md`:

| Layer | Directory | Imports | Holds |
|---|---|---|---|
| Foundation | `lib/calendar_kit/foundation/` | Of Flutter, `package:flutter/widgets.dart` and the libraries below it; of the package, the calendar and scheduling barrels | `CalendarKitThemeData`, `CalendarKitLocalizations` and its English default, `CalendarSettings`, `CalendarKitEntryStyle` and its function type, `CalendarZoneManagingController`, the form delegate, `CalendarEntryFormDelegate`, with its fields, session and refusal, `CalendarEntryKind`, a kind a create's picker offers, and `CalendarRepeat`, how a series repeats, with its summary, `calendarRecurrenceSummaryOf` |
| Material | `lib/calendar_kit/material/` | The foundation's, `package:material_ui/material_ui.dart`, the foundation layer's files and the sliver_tree barrel | `CalendarKitTheme` and `CalendarKitThemeExtension`, the settings sheet and its sections, the schedule editor, heading, summary and overlap notice, the styled entry builders, `CalendarKitEntryBuilders` with its block, chip and card, the entry form, `CalendarEntryForm`, with its openers, its create's kind picker and delete confirmation, `CalendarLabeledFormField`, a form field under its label, the schema delegate, `CalendarSchemaFormDelegate`, with its field specs, the repeat field, `CalendarRepeatField`, and the edit-scope choice, `showCalendarEditScopeChoice`, the workspace, `CalendarWorkspace`, with its controller, `CalendarWorkspaceController`, whose `CalendarWorkspaceController.zoned` takes a `CalendarZonedDataSource` and whose sheet over such a store offers no device zone |

## Conventions that cut across every layer

- **Imports run up the table.** A kit file imports the kit's files by
  relative paths, the Material layer the foundation's and never the
  reverse, and reaches the calendar, scheduling and sliver_tree modules
  only through their barrels, `lib/calendar/calendar.dart`,
  `lib/scheduling/scheduling.dart` and `lib/sliver_tree/sliver_tree.dart`,
  never through the package barrel, `lib/widgets_extended.dart`. No kit
  file imports `package:flutter/material.dart`,
  `package:flutter/cupertino.dart`, `package:cupertino_ui/` or
  `package:timezone/`, and no file under `lib/calendar/` or
  `lib/scheduling/` imports the kit.
- **The demo's own code stays in the demo.** The kit holds nothing that
  `demos/workspace_calendar/` owns: no item type or schema of the demo's,
  no JSON envelope, API, mock or seed, and no Harbor value. No kit file
  builds a colour from a value or a `Cubic` curve: an app's palette and
  curves reach the parts through the kit theme, and reach the styled entry
  builders' colours, text styles and icons through the calendar theme the
  view around them draws with.
- **One barrel.** `lib/calendar_kit/calendar_kit.dart` is the kit's public
  surface, which the package barrel re-exports, and exports through
  explicit `show` clauses; anything it does not show is internal, whatever
  its name. The keys and debug counters the parts declare stay unshown: a
  test imports them from the kit file that declares them.
- **Class modifiers.** Each class the barrel shows says how a host builds
  on it: one a host extends (`CalendarKitLocalizations` and its English
  default, `CalendarEntryFormDelegate` and `CalendarEntryFormFields`) is
  `base`, the widgets are neither, and every other class is `final`.
- **The kit theme.** A part draws with the theme `CalendarKitTheme.of`
  gives: the nearest `CalendarKitTheme`'s, else the Material theme's
  `CalendarKitThemeExtension`, else defaults derived from the colour scheme
  over the calendar theme a `CalendarView` there draws with
  (`CalendarThemeExtension.themeOf`), else that calendar theme's defaults.
  Where the platform asks for no animations, it gives every motion off. The
  styled entry builders draw their colours, text styles and icons from the
  calendar theme the view around them draws with (`CalendarTheme.of`), as
  the views do, and their card menu's motion from the kit theme. A
  widget that draws with the kit theme or the kit strings reads them in its
  `build`, or its State's `build` or `didChangeDependencies`; a method or
  builder takes what its widget read, and no read lies in a handler, an
  animation builder, a paint or a layout. A handler that starts a motion
  after a build runs on the motion of its family that its State's `build`
  or `didChangeDependencies` resolved, from the kit theme or from a theme
  its widget takes.
- **Motion families.** The kit theme holds four `AnimationStyle`s:
  `quickMotion` for the Material parts' small motions, a menu's and a chip's
  delete button; `standardMotion` for every motion the parts run themselves,
  each over its `duration` both ways, forward on its `curve` and, where a
  part reverses a curve, back on `standardReverseCurve`; `surfaceMotion` for
  the settings sheet's and the entry form's routes, the form's snack bar and
  the workspace's snack bars; and `dialogMotion` for the delete confirmation
  and the edit-scope choice. A standard motion of zero duration is off in
  every part, which then shows each change at once: it builds no
  `AnimatedSize` for it, its tree rows take `TreeAnimationStyle.disabled`,
  and a scroll that would animate jumps.
- **The kit strings.** Each word a part shows that the calendar's strings
  lack is a whole label of `CalendarKitLocalizations`, read through
  `CalendarKitLocalizations.of`, whose English default is
  `DefaultCalendarKitLocalizations`. A word `CalendarLocalizations` already
  gives, such as its zone search hint, chip removal tooltip and All day
  label, comes from it, so an app that translates the calendar translates
  the kit's shared words with it. A part formats times, days and offsets
  with `CalendarLocalizations` and `MaterialLocalizations`, and passes the
  results to the kit member that joins them.
- **Series writes ask the store.** A part offers, for an occurrence's
  edit, move or delete, the scopes the store's options query
  (`CalendarStore.occurrenceEditOptions`,
  `CalendarStore.occurrenceDeleteOptions`) answers, lets the repeat field
  change the rule where its `mayChangeRule` holds, shows the repeat it
  answers from the occurrence on, and states a repeat it sends from the
  occurrence on (`CalendarOccurrenceEdit.repeatFromOccurrence`); it
  mirrors no rule of the store's writes. The entry form holds its build's
  answer until a store notification, a store it takes, a clock it takes
  reading another minute, a schedule change or the minute's turn, keeps
  it while its own send is in flight, and asks over
  `CalendarSeriesRules.defaultHorizonDays` everywhere but the write
  itself, since no answer reads the horizon.
- **Reader calls.** A part calls a reader method that can notify, such as
  `prefetch` or `retry`, from a gesture, a Save or after the frame, never
  during a build: a read the source answers within the call notifies the
  store's listeners at once. The entry form reads the days its check names
  unread after the frame, and has Save wait on them.
- **Shared with the scheduling and calendar modules.** The naming of shown
  helpers, the general rules of API growth, civil days, the demo's data
  code and tests mirroring the layers are conventions
  `shared-calendar-conventions.md` states for each module.
