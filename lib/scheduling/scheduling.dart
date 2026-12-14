/// The scheduling core of a host's entries, without a widget: civil days on
/// the local wall clock or the clock of a zone a store is given
/// ([CalendarDates], [CalendarWeekdaySet],
/// [CalendarDayHours], [CalendarMonthGrid]); recurrence rules, the
/// patterns of civil dates a series repeats on, and their endings
/// ([CalendarRecurrenceRule], [CalendarRecurrenceEnd]); availability, the
/// weekly hours, repeating hours on a recurrence rule
/// ([CalendarRepeatingHours]) and dated exceptions a resource or a calendar
/// may be booked in, on the clock of the zone it names
/// ([CalendarAvailability]);
/// [CalendarEntry], with the host's payload and the [CalendarResource]s it
/// is booked on; the [CalendarSeries] repeating an entry on a rule, its
/// occurrences' keys and their own changes ([CalendarOccurrenceKey],
/// [CalendarOccurrenceChange]); the [CalendarDataSource] contract with the
/// [CalendarAvailabilitySource] beside it, on the device's clock, and
/// their counterparts on a named zone's, [CalendarZonedDataSource] and
/// [CalendarZonedAvailabilitySource]; the limits on edits
/// ([CalendarEditPolicy], [CalendarEditRules], [NoOverlapsPolicy]'s
/// overlap rule, the per-resource [NoResourceOverlapsPolicy], the booking
/// rules on [CalendarBookingRule], among them the availability and
/// notice-and-horizon rules, [CalendarAvailabilityRule] and
/// [CalendarBookingWindowRule], and [HistoryLockPolicy]); the
/// [CalendarSchedule] a form edits and its [CalendarScheduleCheck]; a
/// [CalendarStore], a [MemoryCalendarStore] of the host's entries and
/// series or a [CachingCalendarStore] reading and writing through a
/// [CalendarDataSource] or a [CalendarZonedDataSource], with the series
/// writes by scope ([CalendarEditScope], [CalendarOccurrenceEdit],
/// [CalendarOccurrenceDelete]) and their check ([CalendarSeriesRules]),
/// which a host's own store runs through [CalendarSeriesTemplate];
/// and the slot
/// search, the first free slots of a length ([CalendarSlotSearch]). The
/// calendar, `CalendarView`, builds on it.
///
/// Experimental: the scheduling module's API may change in any release, a
/// patch release included, until it is declared stable.
library;

export 'dates/calendar_availability.dart'
    show
        CalendarAvailability,
        CalendarDatedHours,
        CalendarExtraHours,
        CalendarHoliday,
        CalendarRepeatingHours,
        CalendarTimeOff,
        CalendarWeeklyHours;
export 'dates/calendar_dates.dart'
    show
        CalendarDates,
        CalendarDayHours,
        CalendarHourLabelFormat,
        CalendarMonthGrid,
        CalendarWeekdaySet,
        Location;
export 'dates/calendar_recurrence.dart'
    show
        CalendarDailyRecurrence,
        CalendarMonthlyRecurrence,
        CalendarMonthlyWeekdayRecurrence,
        CalendarRecurrenceEnd,
        CalendarRecurrenceRule,
        CalendarWeeklyRecurrence,
        CalendarYearlyRecurrence;
export 'entries/calendar_data_source.dart'
    show
        CalendarAllChanged,
        CalendarAvailabilityChanged,
        CalendarAvailabilityDaysChanged,
        CalendarAvailabilitySource,
        CalendarDataSource,
        CalendarDaysChanged,
        CalendarEntryPut,
        CalendarEntryRemoved,
        CalendarSeriesPut,
        CalendarSeriesRemoved,
        CalendarSourceAvailability,
        CalendarSourceChange,
        CalendarZonedAvailabilityDaysChanged,
        CalendarZonedAvailabilitySource,
        CalendarZonedDataSource,
        CalendarZonedDaysChanged,
        CalendarZonedRead,
        CalendarZonedSeriesSource,
        CalendarZonedSeriesSourceWrite;
export 'entries/calendar_entry.dart' show CalendarCreateRange, CalendarEntry;
export 'entries/calendar_occurrence.dart'
    show CalendarOccurrenceChange, CalendarOccurrenceKey;
export 'entries/calendar_resource.dart' show CalendarResource;
export 'entries/calendar_schedule.dart' show CalendarSchedule;
export 'entries/calendar_series.dart' show CalendarSeries;
export 'policy/availability_rules.dart'
    show
        CalendarAvailabilityRule,
        CalendarBookingWindow,
        CalendarBookingWindowRule,
        CalendarScheduleClosed,
        CalendarScheduleTooFar,
        CalendarScheduleTooSoon,
        CalendarScheduleUnavailable;
export 'policy/booking.dart'
    show
        CalendarBookedEntries,
        CalendarBookingAnswer,
        CalendarBookingRange,
        CalendarBookingReader,
        CalendarScheduleUnreadDays,
        CalendarScheduleWarning,
        CalendarStartLimits;
export 'policy/booking_rules.dart'
    show
        CalendarBufferRule,
        CalendarCapacityRule,
        CalendarScheduleBufferRefused,
        CalendarScheduleCapacityRefused;
export 'policy/edit_policy.dart'
    show
        CalendarBookingAsk,
        CalendarBookingRule,
        CalendarChange,
        CalendarEditPolicy,
        CalendarNow,
        CalendarOverlapCandidate,
        CalendarOverlapRule,
        CalendarResizeEdges,
        CalendarStartAsk,
        DayLimitPolicy,
        NoOverlapsPolicy,
        NoResourceOverlapsPolicy,
        UnrestrictedEditPolicy;
export 'policy/edit_rules.dart' show CalendarEarliestStart, CalendarEditRules;
export 'policy/history_lock_policy.dart' show HistoryLockPolicy;
export 'policy/schedule_check.dart'
    show CalendarScheduleCheck, CalendarScheduleOptions;
export 'policy/schedule_problem.dart'
    show
        CalendarScheduleAllDayNotAllowed,
        CalendarScheduleBeforeEarliest,
        CalendarScheduleEndInPast,
        CalendarScheduleEndNotAfterStart,
        CalendarScheduleEndSkipped,
        CalendarScheduleKindKept,
        CalendarScheduleLocked,
        CalendarScheduleOutsideHours,
        CalendarScheduleOverlapRefused,
        CalendarSchedulePastDay,
        CalendarScheduleProblem,
        CalendarScheduleRefused,
        CalendarScheduleSpansDays,
        CalendarScheduleStartKept,
        CalendarScheduleStartSkipped,
        CalendarScheduleTooManyDays;
export 'store/caching_calendar_store.dart' show CachingCalendarStore;
export 'store/calendar_conflict_report.dart'
    show CalendarConflictQuery, CalendarConflictReport, CalendarEntryConflict;
export 'store/calendar_series_template.dart'
    show CalendarSeriesEdit, CalendarSeriesTemplate;
export 'store/calendar_series_write.dart'
    show
        CalendarEditScope,
        CalendarOccurrenceCheck,
        CalendarOccurrenceDelete,
        CalendarOccurrenceDeleteOptions,
        CalendarOccurrenceEdit,
        CalendarOccurrenceEditOptions,
        CalendarSeriesRules,
        CalendarSeriesWrite;
export 'store/calendar_slot_search.dart'
    show
        CalendarSlot,
        CalendarSlotQuery,
        CalendarSlotSearch,
        CalendarStoreSlotSearch;
export 'store/calendar_store.dart'
    show
        CalendarEntryReader,
        CalendarHoursException,
        CalendarLoadStatus,
        CalendarOccurrenceMissingException,
        CalendarSeriesRefusedException,
        CalendarShownEntry,
        CalendarStaleDays,
        CalendarStore,
        CalendarStoreConflictReport,
        CalendarStoreException,
        CalendarWritePendingException,
        compareCalendarEntries;
export 'store/memory_calendar_store.dart'
    show CalendarEntryChanged, CalendarSeriesChanged, MemoryCalendarStore;
