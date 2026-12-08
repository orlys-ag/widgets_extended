/// The calendar kit: the parts an app builds a calendar screen from around
/// `CalendarView`, generic over the entry payload `T`. Its theme,
/// [CalendarKitThemeData], comes from a [CalendarKitTheme] above a part, a
/// [CalendarKitThemeExtension] in the Material theme, or defaults derived
/// from the ambient calendar theme and colour scheme; its words from
/// [CalendarKitLocalizations], with an English default; and
/// [CalendarSettings] holds a calendar's settings and builds the edit
/// policy they give, which [showCalendarSettings] opens a
/// [CalendarSettingsSheet] on, a sheet of six sections an app may also
/// place on their own. An entry's form edits its schedule with a
/// [CalendarScheduleEditor] under a [CalendarScheduleHeading], over a page
/// that a [CalendarScheduleSummary] writes the schedule above once its rows
/// scroll away, with a [CalendarScheduleOverlapNotice] of the entries the
/// schedule overlaps. A view's entries draw in the [CalendarKitEntryStyle]
/// an app gives each through the builders of a [CalendarKitEntryBuilders],
/// as a [CalendarKitEntryBlock], a [CalendarKitEntryChip] and a
/// [CalendarKitEntryCard]. A [CalendarEntryForm] creates, edits or shows an
/// entry over those schedule parts, its fields made by a
/// [CalendarEntryFormDelegate] through a [CalendarEntryFormSession], a
/// refused write worded by a [CalendarEntryFormRefusal], its fields under
/// their labels as a [CalendarLabeledFormField] draws them; it opens in a
/// sheet through [showCalendarEntryCreateForm], which may first offer the
/// [CalendarEntryKind]s a new entry may start as,
/// [showCalendarEntryEditForm] and [showCalendarEntryDetails], and asks
/// before a delete as [showCalendarEntryDeleteConfirmation] does. A
/// [CalendarSchemaFormDelegate] makes an entry's fields from a list of
/// [CalendarFormFieldSpec]s, a choice's options [CalendarFormChoice]s, and
/// converts their values to and from the entry's payload. A
/// [CalendarWorkspace] is the body of an app's calendar screen, a
/// `CalendarView` with the settings sheet, the entry forms and the delete
/// confirmation, whose state that outlives a build, its store, calendar
/// controller, zones and settings, is a [CalendarWorkspaceController]. A
/// [CalendarRepeatField] edits how a series repeats, a [CalendarRepeat],
/// whether a new series or one an occurrence's form changes from that
/// occurrence on, which [calendarRecurrenceSummaryOf] words, and
/// [showCalendarEditScopeChoice] asks which occurrences of a series a
/// change reaches.
///
/// The kit builds on the calendar module,
/// `package:widgets_extended/calendar/calendar.dart`, and the scheduling
/// module, `package:widgets_extended/scheduling/scheduling.dart`.
///
/// Experimental: the calendar kit's API may change in any release, a patch
/// release included, until it is declared stable.
library;

export 'foundation/calendar_entry_form_delegate.dart'
    show
        CalendarEntryFormDelegate,
        CalendarEntryFormFields,
        CalendarEntryFormRefusal,
        CalendarEntryFormSession;
export 'foundation/calendar_entry_kind.dart' show CalendarEntryKind;
export 'foundation/calendar_kit_entry_style.dart'
    show CalendarKitEntryStyle, CalendarKitEntryStyleOf;
export 'foundation/calendar_kit_localizations.dart'
    show CalendarKitLocalizations, DefaultCalendarKitLocalizations;
export 'foundation/calendar_kit_theme_data.dart' show CalendarKitThemeData;
export 'foundation/calendar_repeat.dart'
    show CalendarRepeat, calendarRecurrenceSummaryOf;
export 'foundation/calendar_settings.dart' show CalendarSettings;
export 'foundation/calendar_zone_managing_controller.dart'
    show CalendarZoneManagingController;
export 'material/calendar_edit_scope_choice.dart'
    show showCalendarEditScopeChoice;
export 'material/calendar_entry_form.dart'
    show
        CalendarEntryForm,
        showCalendarEntryCreateForm,
        showCalendarEntryDeleteConfirmation,
        showCalendarEntryDetails,
        showCalendarEntryEditForm;
export 'material/calendar_kit_entry_builders.dart'
    show
        CalendarKitEntryBlock,
        CalendarKitEntryBuilders,
        CalendarKitEntryCard,
        CalendarKitEntryChip;
export 'material/calendar_kit_theme.dart'
    show CalendarKitTheme, CalendarKitThemeExtension;
export 'material/calendar_labeled_form_field.dart'
    show CalendarLabeledFormField;
export 'material/calendar_repeat_field.dart' show CalendarRepeatField;
export 'material/calendar_schedule_editor.dart'
    show CalendarScheduleEditor, CalendarScheduleEditorState;
export 'material/calendar_schedule_heading.dart' show CalendarScheduleHeading;
export 'material/calendar_schedule_overlap_notice.dart'
    show CalendarScheduleOverlapNotice;
export 'material/calendar_schedule_summary.dart' show CalendarScheduleSummary;
export 'material/calendar_schema_form_delegate.dart'
    show CalendarFormChoice, CalendarFormFieldSpec, CalendarSchemaFormDelegate;
export 'material/calendar_settings_sheet.dart'
    show
        CalendarSettingsDaysSection,
        CalendarSettingsHoursSection,
        CalendarSettingsOverlapSection,
        CalendarSettingsSheet,
        CalendarSettingsSlotSection,
        CalendarSettingsStepSection,
        CalendarSettingsZoneSection,
        showCalendarSettings;
export 'material/calendar_workspace.dart'
    show CalendarWorkspace, CalendarWorkspaceController;
