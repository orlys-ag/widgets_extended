---
paths:
  - "lib/calendar/composition/*.dart"
  - "lib/calendar/composition/**/*.dart"
---

# calendar architecture: composition

The contract of `CalendarView`, `CalendarController`, the header, the zone panel and the default chrome. The conventions every layer follows are in `calendar.md` and `shared-calendar-conventions.md`.

- **Imports**: of Flutter, `package:material_ui/material_ui.dart`,
  `package:cupertino_ui/cupertino_ui.dart` and the libraries below them;
  the scheduling module, through
  `lib/scheduling/scheduling.dart`; and the board and sliver_tree modules.
- **`CalendarView`** offers in its view menu the views its parameters list,
  opening on the one they name, and builds no `Scaffold` or app bar. Its
  configuration is its parameters, and it shows and schedules in its
  store's hours, keeping none of its own, and draws on its store's zone,
  every day it holds or reports starting on that zone's clock.
- **`CalendarController`** is listenable and holds the view, the selected
  day, the visible range and the zoom sizes, which the host sets and listens
  to.
- **The header** (the title, the chevrons, the Today button, the view
  button and its menu, and the month picker) is built in; a parameter
  hides it and a builder replaces it.
- **The zone panel** (`CalendarZonePanel`) lists inline the device's zone,
  the zones a host's `CalendarZoneController` holds and every loaded zone,
  and reports the one the user picks. A panel told it offers no device zone
  (`offersDeviceZone`), as over a store that refuses one, lists no device
  row and lets the marked zone stay held, so it reports no null.
- **The default chrome**: the defaults for the header's menu and tooltips
  and for the loading and failure states, and the theme's Material adapter,
  which resolves a `ThemeExtension` and the host's `ColorScheme` into the
  `CalendarTheme` above the views.
