/// The calendar kit: the parts an app builds a calendar screen from around
/// `CalendarView`, generic over the entry payload `T`. Its theme,
/// [CalendarKitThemeData], comes from a [CalendarKitTheme] above a part, a
/// [CalendarKitThemeExtension] in the Material theme, or defaults derived
/// from the ambient calendar theme and colour scheme; its words from
/// [CalendarKitLocalizations], with an English default; and
/// [CalendarSettings] holds a calendar's settings and builds the edit
/// policy they give.
///
/// The kit builds on the calendar module,
/// `package:widgets_extended/calendar/calendar.dart`, and the scheduling
/// module, `package:widgets_extended/scheduling/scheduling.dart`.
///
/// Experimental: the calendar kit's API may change in any release, a patch
/// release included, until it is declared stable.
library;

export 'foundation/calendar_kit_entry_style.dart'
    show CalendarKitEntryStyle, CalendarKitEntryStyleOf;
export 'foundation/calendar_kit_localizations.dart'
    show CalendarKitLocalizations, DefaultCalendarKitLocalizations;
export 'foundation/calendar_kit_theme_data.dart' show CalendarKitThemeData;
export 'foundation/calendar_settings.dart' show CalendarSettings;
export 'material/calendar_kit_theme.dart'
    show CalendarKitTheme, CalendarKitThemeExtension;
