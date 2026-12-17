/// A calendar of a host's entries in Agenda, Day, Week and Month views:
/// [CalendarView] over a [CalendarStore], such as a [MemoryCalendarStore]
/// of the host's entries or a [CachingCalendarStore] reading and writing
/// through the host's [CalendarDataSource].
///
/// The calendar builds on the scheduling module,
/// `package:widgets_extended/scheduling/scheduling.dart`, and shows every
/// name that barrel shows.
///
/// Experimental: the calendar's API may change in any release, a patch
/// release included, until it is declared stable.
library;

export '../scheduling/scheduling.dart'
    show
        CachingCalendarStore,
        CalendarAllChanged,
        CalendarAvailability,
        CalendarAvailabilityChanged,
        CalendarAvailabilityDaysChanged,
        CalendarAvailabilityRule,
        CalendarAvailabilitySource,
        CalendarBookedEntries,
        CalendarBookingAnswer,
        CalendarBookingAsk,
        CalendarBookingRange,
        CalendarBookingReader,
        CalendarBookingRule,
        CalendarBookingWindow,
        CalendarBookingWindowRule,
        CalendarBufferRule,
        CalendarCapacityRule,
        CalendarChange,
        CalendarConflictQuery,
        CalendarConflictReport,
        CalendarCreateRange,
        CalendarDailyRecurrence,
        CalendarDataSource,
        CalendarDatedHours,
        CalendarDates,
        CalendarDayHours,
        CalendarDaysChanged,
        CalendarEarliestStart,
        CalendarEditPolicy,
        CalendarEditRules,
        CalendarEditScope,
        CalendarEntry,
        CalendarEntryChanged,
        CalendarEntryConflict,
        CalendarEntryPut,
        CalendarEntryReader,
        CalendarEntryRemoved,
        CalendarExtraHours,
        CalendarHoliday,
        CalendarHourLabelFormat,
        CalendarHoursException,
        CalendarLoadStatus,
        CalendarMonthGrid,
        CalendarMonthlyRecurrence,
        CalendarMonthlyWeekdayRecurrence,
        CalendarNow,
        CalendarOccurrenceChange,
        CalendarOccurrenceCheck,
        CalendarOccurrenceDelete,
        CalendarOccurrenceDeleteOptions,
        CalendarOccurrenceEdit,
        CalendarOccurrenceEditOptions,
        CalendarOccurrenceKey,
        CalendarOccurrenceMissingException,
        CalendarOverlapCandidate,
        CalendarOverlapRule,
        CalendarRecurrenceEnd,
        CalendarRecurrenceRule,
        CalendarRepeatingHours,
        CalendarResizeEdges,
        CalendarResource,
        CalendarSchedule,
        CalendarScheduleAllDayNotAllowed,
        CalendarScheduleBeforeEarliest,
        CalendarScheduleBufferRefused,
        CalendarScheduleCapacityRefused,
        CalendarScheduleCheck,
        CalendarScheduleClosed,
        CalendarScheduleEndInPast,
        CalendarScheduleEndNotAfterStart,
        CalendarScheduleEndSkipped,
        CalendarScheduleKindKept,
        CalendarScheduleLocked,
        CalendarScheduleOptions,
        CalendarScheduleOutsideHours,
        CalendarScheduleOverlapRefused,
        CalendarSchedulePastDay,
        CalendarScheduleProblem,
        CalendarScheduleRefused,
        CalendarScheduleSpansDays,
        CalendarScheduleStartKept,
        CalendarScheduleStartSkipped,
        CalendarScheduleTooFar,
        CalendarScheduleTooManyDays,
        CalendarScheduleTooSoon,
        CalendarScheduleUnavailable,
        CalendarScheduleUnreadDays,
        CalendarScheduleWarning,
        CalendarSeries,
        CalendarSeriesChanged,
        CalendarSeriesEdit,
        CalendarSeriesPut,
        CalendarSeriesRefusedException,
        CalendarSeriesRemoved,
        CalendarSeriesRules,
        CalendarSeriesTemplate,
        CalendarSeriesWrite,
        CalendarShownEntry,
        CalendarSlot,
        CalendarSlotQuery,
        CalendarSlotSearch,
        CalendarSourceAvailability,
        CalendarSourceChange,
        CalendarStaleDays,
        CalendarStartAsk,
        CalendarStartLimits,
        CalendarStore,
        CalendarStoreConflictReport,
        CalendarStoreException,
        CalendarStoreSlotSearch,
        CalendarTimeOff,
        CalendarWeekdaySet,
        CalendarWeeklyHours,
        CalendarWeeklyRecurrence,
        CalendarWritePendingException,
        CalendarYearlyRecurrence,
        CalendarZonedAvailabilityDaysChanged,
        CalendarZonedAvailabilitySource,
        CalendarZonedDataSource,
        CalendarZonedDaysChanged,
        CalendarZonedRead,
        CalendarZonedSeriesSource,
        CalendarZonedSeriesSourceWrite,
        DayLimitPolicy,
        HistoryLockPolicy,
        Location,
        MemoryCalendarStore,
        NoOverlapsPolicy,
        NoResourceOverlapsPolicy,
        UnrestrictedEditPolicy,
        compareCalendarEntries;
export 'composition/calendar_date_time_picker.dart' show CalendarDateTimePicker;
export 'composition/calendar_day_picker.dart'
    show CalendarDayPicker, CalendarDayPickerView;
export 'composition/calendar_header.dart'
    show
        CalendarHeaderBuilder,
        CalendarHeaderDetails,
        CalendarStepUnit,
        CalendarViewKind,
        defaultCalendarHeaderBuilder;
export 'composition/calendar_layout.dart'
    show
        CalendarLayoutBuilder,
        CalendarLayoutDetails,
        defaultCalendarLayoutBuilder;
export 'composition/calendar_theme_extension.dart' show CalendarThemeExtension;
export 'composition/calendar_view.dart' show CalendarController, CalendarView;
export 'composition/calendar_zone_panel.dart'
    show CalendarZoneController, CalendarZonePanel;
export 'presentation/calendar_activity_indicator.dart'
    show CalendarActivityIndicator;
export 'presentation/calendar_builders.dart'
    show
        CalendarAddButtonBuilder,
        CalendarAddButtonDetails,
        CalendarAgendaHeaderBuilder,
        CalendarAgendaHeaderDetails,
        CalendarBlockBuilder,
        CalendarBlockDetails,
        CalendarCardBuilder,
        CalendarCardDetails,
        CalendarChipBuilder,
        CalendarChipDetails,
        CalendarFailureBuilder,
        CalendarFailureState,
        CalendarLoadingBuilder,
        CalendarLoadingState,
        CalendarStateSite,
        calendarCardStripExtent;
export 'presentation/calendar_defaults.dart'
    show
        defaultCalendarAddButtonBuilder,
        defaultCalendarAgendaHeaderBuilder,
        defaultCalendarBlockBuilder,
        defaultCalendarCardBuilder,
        defaultCalendarChipBuilder,
        defaultCalendarFailureBuilder,
        defaultCalendarLoadingBuilder;
export 'presentation/calendar_localizations.dart'
    show CalendarLocalizations, DefaultCalendarLocalizations;
export 'presentation/calendar_theme.dart' show CalendarTheme, CalendarThemeData;
export 'views/create_details.dart'
    show CalendarCreateDetails, CalendarCreateRefusal;
export 'views/month_board.dart' show CalendarMonthLayout;
export 'views/move_request.dart' show CalendarMoveKind, CalendarMoveRequest;
export 'views/time_picker.dart' show CalendarTimePicker;
export 'views/view_details.dart' show CalendarEntryTapDetails;
