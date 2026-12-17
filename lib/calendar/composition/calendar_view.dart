/// The calendar: its four views composed under a header and the folding
/// calendar card, and the controller a host sets and listens to.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '../../scheduling/scheduling.dart';
import '../presentation/calendar_builders.dart';
import '../presentation/calendar_theme.dart';
import '../views/create_details.dart';
import '../views/day_list.dart';
import '../views/month_board.dart';
import '../views/month_picker.dart';
import '../views/move_request.dart';
import '../views/pinch_zoom.dart' as pinch;
import '../views/timed_grid.dart';
import '../views/view_details.dart';
import 'calendar_card.dart';
import 'calendar_card_controller.dart';
import 'calendar_header.dart';
import 'calendar_layout.dart';
import 'calendar_theme_extension.dart';

part 'calendar_controller.dart';

/// A range of days, both inclusive.
typedef _Range = ({DateTime first, DateTime last});

/// The error a [CalendarView] given [views] throws from its build: for an
/// empty list, and for a list that names a view twice, the first view it
/// names twice; null for a list that names each of its views once.
ArgumentError? calendarViewsError(List<CalendarViewKind> views) {
  if (views.isEmpty) {
    return ArgumentError.value(views, "views", "lists no view");
  }
  final seen = <CalendarViewKind>{};
  for (final view in views) {
    if (!seen.add(view)) {
      return ArgumentError.value(views, "views", "lists ${view.name} twice");
    }
  }
  return null;
}

/// The view a calendar listing [views] shows for [requested]: [requested]
/// where [views] lists it, and otherwise the first view [views] lists.
CalendarViewKind calendarOpeningView(
  List<CalendarViewKind> views,
  CalendarViewKind? requested,
) {
  if (requested != null && views.contains(requested)) {
    return requested;
  }
  return views.first;
}

/// A calendar of [store]'s entries in the views [views] lists, under a
/// header that names the month and switches between them.
///
/// The views:
///
/// - Agenda: the calendar card's month over a list of the days, one after
///   another, each day's entries beside their times and lengths. The month
///   is a `MonthStrip` under the weekdays' abbreviations, one month at
///   a time, each day a cell with its number on a circle. A tap selects a
///   day, and the arrow keys move the selection once a tap has
///   given the month focus. A horizontal drag
///   slides the next or the previous month in, the card's height
///   following, a fling carrying it past several months; the chevrons
///   slide it a month at a time. None of them selects: the header names
///   the month the card shows, and [CalendarController.goTo] of the
///   selected day brings it back. The list runs both ways from the
///   selected day: a selected day scrolls to its top, and a drag or a
///   fling of the list selects each day it brings to the top, its header
///   sticking while its entries scroll under it. An entry wholly outside
///   the store's hours shows only in a count on a notice banner. A line
///   marks the current time over the rows of the clock's day. Where
///   [editable], each card's builder receives the
///   [CalendarCardDetails.onEdit] and [CalendarCardDetails.onDelete]
///   [editPolicy] allows ([CalendarEditPolicy.mayEdit],
///   [CalendarEditPolicy.mayDelete]), which report through [onEditRequest]
///   and [onDeleteRequest], the default card offering neither; and where
///   [showsAgendaGapRows] too, the list marks each gap in the hours with a
///   dashed row whose button reports a create through [onCreateRange],
///   marking the row until the create's future completes or a later create
///   moves the mark. A
///   drag of the list folds the month into the week of the selected day,
///   and the pull tab under the card folds or unfolds it as far as a drag
///   on it moves, a tap on it switching; a downward drag on the folded
///   strip unfolds it too. Once folded the week strip takes its place,
///   opening on that week.
/// - Day: the calendar card over a timed grid of the selected day, with no
///   day header, whose blocks show their times and summaries. The card
///   folds and unfolds as in Agenda, a drag up the grid folding it; folded,
///   its week strip is a week's worth of days whose days a tap selects and
///   which a drag slides day by day without selecting, the header naming
///   the month of the day at its middle.
/// - Week: a timed grid of the selected day's week under the header's
///   card, its days in columns under a day header whose tap selects a day.
/// - Month: the month's weeks under the header's card, each entry a chip
///   on the days it covers, from its start's day to the last day it has a
///   part in, the weeks laid out as [monthLayout] says. A
///   tap on a chip reports the entry, and a tap anywhere else on a day
///   opens that day in Day where [views] lists Day, and otherwise selects
///   it. Where [editable], a long press on a day reports a create through
///   [onCreateRange] at the day's first step from the earliest start
///   [editPolicy] gives it ([CalendarEditPolicy.earliestStartOn]) that no
///   entry shares, or, where [CalendarEditPolicy.allowsOverlaps] is false
///   and none is, at the first whose sharing entries
///   [CalendarEditPolicy.mayOverlap] all lets the create share, or where
///   it is true, at the first sharing time with any; and marks the day
///   until the create's future completes or a later create moves the
///   mark. It selects the day when it is in the month; or, where the rules
///   leave no such step, it reports their refusal through
///   [onCreateRefused] and marks nothing.
///   Under [CalendarEditPolicy.refusesOverlapsByResource] only entries
///   booked on one of [createResources], which the report books, count as
///   sharing a step. Where the policy holds booking rules
///   ([CalendarEditPolicy.bookingRules]), a step is taken only where they
///   admit it, and they refuse a step whose range for a rule holds a day
///   the store has not read, or a day it has read whose availability it
///   does not know ([CalendarScheduleUnreadDays]); where they leave no
///   step, as where that range holds such a day for every step, it
///   reports the refusal. Where [dayCreatesAllDay], the long press reports
///   an all-day create over the day instead, as [dayCreatesAllDay] says.
///
/// The calendar card opens on its month, in every view. A change of view,
/// whether a menu pick, the view shown picked again, a set of
/// [CalendarController.view], new [views] or a tap on a day in Month,
/// leaves the card and the month picker as they are: Agenda and Day show
/// the card folded or not as it was, on the month a chevron or a slide
/// moved it to and with its strip on the days a drag moved it to; Week and
/// Month, which show no card, show the selected day's week or month,
/// which the header names, and leave the card waiting for Agenda or Day.
/// An open month picker stays open on its year.
///
/// An entry runs from its start to its end ([CalendarEntry]): Week and Day
/// draw a timed entry as one block per shown day it covers, at its exact
/// minutes, and an all-day entry as a bar across those days in a strip
/// above the hours, and Agenda lists it under each day it covers with that
/// day's part of it. In Week and Day a tap on a block or a bar, and in
/// Month on a chip, reports the stored entry through [onEntryTap]. Where
/// [editable], Week's and Day's blocks move, keeping
/// the entry's length and its kind, and resize, each by steps, a bar
/// dropped on a step makes its entry a timed one, an hour long there, and a block dropped on
/// a day of the strip makes its entry all-day on that day; in Week bars
/// move and resize by days. Each
/// move and resize lands as a [CalendarMoveRequest], which [onMoveRequest]
/// receives, or with none [store] writes ([CalendarStore.requestMove]). A
/// press on an empty step or strip day starts a create once held for the
/// long-press timeout, or, with a mouse, a stylus or a trackpad, once moved
/// more than 4 logical pixels; a tap or a click creates nothing. The drag
/// that follows reports through [onCreateRange] one continuous range over
/// the steps, across days too, or over the strip's empty days an all-day
/// range of them, and one let go where it began reports that step or day;
/// the range stays marked until its future completes.
/// Where [editable] is false the calendar is read-only. Where it is true
/// [editPolicy] limits what the gestures change and where a new entry may
/// start ([CalendarEditPolicy]). A pinch of two
/// fingers on Week's, Day's or Month's grid sets the controller's zoom
/// sizes. A selected day is always on a weekday [weekdays] shows. Every
/// view rings today's number.
///
/// The header's chevrons step a day in Day, a week in Week and in folded
/// Agenda, and a month in unfolded Agenda and in Month. A tap on the
/// title opens the month picker until the title is tapped again: in
/// Agenda's and Day's card it fades in over the days, the card's height
/// moving from theirs to its; in Week and Month it fades in
/// under the header as the header's card grows to hold it. While it shows,
/// the title names its year, and the chevrons or a swipe across it step a
/// year; a month picked selects its day of the selected day's day of the
/// month, as a month step does. The header's Today button shows while a
/// tap on it would change the day the calendar shows: while the selected
/// day is not the shown day nearest today, which it selects, or the card
/// or the strip has moved off the selected day, which it brings back; the
/// month picker alone does not show it, and a tap closes the picker. Its
/// view button, the icon of the view shown, opens the view menu.
/// [headerBuilder] builds the header in place of the built-in one, and
/// [showsHeader] false builds none, nor in Week and Month the header's
/// card. The built-in header puts a transparent [Material] above itself
/// where none is above. Its view menu reads the
/// [MaterialLocalizations] of `material_ui` above the calendar; where the
/// app gives none, as one on `package:flutter/material.dart`, whose
/// localizations are types apart, gives none, the calendar puts in the US
/// English ones a `material_ui` [MaterialApp] gives by default.
///
/// [controller] holds the view and the selected day, which the host sets
/// and listens to, the range of days the calendar asks [store] to show,
/// and the zoom sizes; with none the calendar makes its own. A store shows
/// one range at a time, so it serves one calendar: two calendars on one
/// store each move it off the other's range when they ask, and the one
/// whose range it does not show draws its views ready only where the
/// store has read their days, until its own next ask.
///
/// The calendar opens no route, dialog or form but the built-in header's
/// view menu, builds no `Scaffold` or app bar, and never writes [store]'s
/// settings. It shows and schedules in the store's hours
/// ([CalendarStore.hours]), and builds again when a set of them notifies.
/// It draws on its store's zone ([CalendarStore.zone]): every view files,
/// places and labels the entries on the zone's clock, the clock is read on
/// it, and each day the calendar holds or hands out, the selected day, the
/// visible range's days and the days the builders' details name included,
/// is the start of a date on it, a `TZDateTime` of the zone typed
/// [DateTime], as are a create range's times. A store with no zone draws on
/// the device's clock. A notify that brings another zone keeps the
/// selected date and Week's and Day's scroll position, moves today to the
/// new clock's date, ends the drags in flight, writing nothing, and moves
/// the entries as any store change does, over the views' motion. Over a
/// [CachingCalendarStore] they move so only where the store kept the shown
/// days read across the change, which a [CachingCalendarStore.readAhead]
/// of 2 does once the store's reads have answered, so a host whose users
/// switch zones over one sets it to 2; otherwise the views draw the
/// loading state over the days the new zone's re-read has not answered.
/// It disposes no store. It draws in the [CalendarTheme]
/// above it; with none, under a [Theme] of `material_ui`, in a
/// [CalendarThemeExtension] of the [ThemeData], or with none the theme
/// [CalendarThemeExtension.fromColorScheme] gives the [ColorScheme]; and
/// with no such [Theme] either, in the built-in theme, as under the theme
/// of an app on `package:flutter/material.dart`, which is a type apart, so
/// such an app gives the calendar its theme through a [CalendarTheme].
/// Under a [Theme] with no [Material] above, it builds a transparent one
/// under it, which sets the theme's `bodyMedium` as the text style the
/// views draw over. The card's fold and the month picker move over the
/// theme's motion.
///
/// [views] lists the views the header's menu offers, in its order; a list
/// that is empty or names a view twice throws an [ArgumentError] from the
/// build, in a release build as in a debug one.
///
/// [slotMinutes] is the slot of Week's and Day's grids, what they draw:
/// the time from one line across the days to the next, whose least height
/// is [CalendarController.minSlotHeight]. [snapMinutes], or [slotMinutes]
/// where it is null, is the step, what the calendar schedules in: the time
/// each row of those grids holds, the step their gestures snap to, the
/// length of the range a create gesture there picks when let go where it
/// began, which is that step and not the slot holding it, the length of
/// the range Agenda's add button creates, and Month's long press where
/// [dayCreatesAllDay] is false, and the grid those round the earliest start [editPolicy] gives a day up to
/// ([CalendarEditPolicy.earliestStartOn]). So at 30-minute slots and
/// 15-minute steps the grids draw a line every half hour and every gesture
/// lands on a quarter hour. The views show and schedule in the store's
/// hours as they are, which a host puts on the slots' grid
/// ([CalendarDayHours.roundedOutTo]). The build throws an [ArgumentError],
/// in every build, after the one for [views]: for a [slotMinutes] that
/// [CalendarDates.slotMinuteChoices] does not hold; then for a
/// [snapMinutes] that it does not hold or that does not divide
/// [slotMinutes]; then for store hours off the slots' grid
/// ([CalendarDayHours.isOnSlotsOf]), named `store.hours`, in the build
/// after a set of them too; and then for an [editPolicy] whose
/// [CalendarEditPolicy.dayLimit] is under 1, named `policy`; and then for
/// a [bottomPadding], and after it an [agendaHeaderGap], that is negative
/// or not finite. The next build that throws none of them builds the views
/// anew.
class CalendarView<T> extends StatefulWidget {
  /// A calendar of [store]'s entries in the views [views] lists.
  const CalendarView({
    super.key,
    required this.store,
    this.controller,
    this.views = CalendarViewKind.values,
    this.editable = false,
    this.showsAgendaGapRows = false,
    this.editPolicy,
    this.createResources = const <CalendarResource>{},
    this.dayCreatesAllDay = false,
    this.slotSearch,
    this.weekdays = CalendarWeekdaySet.all,
    this.slotMinutes = CalendarDates.defaultSlotMinutes,
    this.snapMinutes,
    this.hourLabelFormat = CalendarHourLabelFormat.twentyFourHour,
    this.monthLayout = CalendarMonthLayout.fitScreen,
    this.clock,
    this.today,
    this.blockBuilder,
    this.chipBuilder,
    this.cardBuilder,
    this.cardExtentOf,
    this.agendaHeaderBuilder,
    this.agendaHeaderExtentOf,
    this.agendaHeaderGap = 0.0,
    this.addButtonBuilder,
    this.loadingBuilder,
    this.failureBuilder,
    this.entryKindOf,
    this.onEntryTap,
    this.onCreateRange,
    this.onMoveRequest,
    this.onEditRequest,
    this.onDeleteRequest,
    this.onCreateRefused,
    this.onCreateReadFailed,
    this.showsHeader = true,
    this.headerBuilder,
    this.layoutBuilder,
    this.bottomPadding = 0.0,
  });

  /// The entries the calendar shows, and the hours it shows and schedules
  /// in ([CalendarStore.hours]). The calendar, not its views, writes to it
  /// a move or a resize no [onMoveRequest] takes
  /// ([CalendarStore.requestMove]). The calendar asks it
  /// to show the range of days its view shows, and never disposes it. The
  /// calendar draws on its zone ([CalendarStore.zone]), the device's clock
  /// where it has none.
  final CalendarStore<T> store;

  /// Holds the view, the selected day, the visible range and the zoom
  /// sizes; null for a controller of the calendar's own. A controller
  /// serves one calendar at a time. One whose view [views] does not list
  /// fails an assertion in a debug build, and shows the first view [views]
  /// lists.
  final CalendarController? controller;

  /// The views the header's menu offers, in its order, each once; the
  /// calendar opens on the first unless [controller] names another. With
  /// one, the built-in header has no view button.
  final List<CalendarViewKind> views;

  /// Whether the calendar takes edits: Week's and Day's blocks move
  /// and resize, a create gesture reports through [onCreateRange], and
  /// Agenda's card builder receives the edit and delete requests, as
  /// [editPolicy] allows. False, the default, makes the calendar
  /// read-only, and the calendar then reads [editPolicy]'s
  /// [CalendarEditPolicy.dayLimit] and [CalendarEditPolicy.allowsOverlaps]
  /// when it takes a policy, and asks it nothing else.
  final bool editable;

  /// Whether an [editable] Agenda marks each gap in the hours that no
  /// entry covers with a dashed row, whose add button reports a create
  /// through [onCreateRange]; false, the default, marks none.
  final bool showsAgendaGapRows;

  /// What may change where [editable], and where a new entry may start
  /// ([CalendarEditPolicy]): Week's and Day's moves, resizes and creates,
  /// Agenda's edit and delete requests and add buttons, Month's long
  /// press, and a tap's [CalendarEntryTapDetails.editable]; null for an
  /// [UnrestrictedEditPolicy]. The calendar asks it at the minute [clock]
  /// reads and the day it marks as today ([CalendarNow]).
  ///
  /// Its [CalendarEditPolicy.dayLimit] is the most days, counting each day
  /// it has any part of, that a create drag across days in Week, over the
  /// steps or across the all-day strip, a strip bar's day-edge resize, and
  /// Week's end handle dragged into a later day may give a range: one
  /// dragged past them is held at the latest range they admit, which a
  /// release requests or reports. A move keeps the days an entry covers,
  /// except where it crosses a midnight, and no limit applies to it. A
  /// policy whose limit is under 1 throws an [ArgumentError] from the
  /// build, in every build, in every view and where not [editable] too.
  ///
  /// Its [CalendarEditPolicy.allowsOverlaps] decides whether Week's and
  /// Day's moves, resizes and creates may give an entry times another
  /// entry shares: where it is true they go over other entries' times as
  /// over free ones, the blocks sharing a day's time side by side; where
  /// it is false none gives times that another timed entry shares unless
  /// [CalendarEditPolicy.mayOverlap] lets the change share them. A move
  /// dropped where the policy refuses lands at the nearest time whose
  /// sharing entries the policy all allows, or where
  /// [CalendarEditPolicy.refusesEveryOverlap] is true at the nearest time
  /// no other entry's block covers, or goes back; and a resize it refuses
  /// stops at the first entry in its way that the policy refuses. A move or
  /// a resize asks about the times it would give, with the stored entry, a
  /// step press about the step's times, with no entry, and a create drag about
  /// the range a release would report, with no entry, at each change of the
  /// step under the pointer, at a store notify and at a new minute; a refusal
  /// holds the range short of the refused entry nearest the step it started on,
  /// or to that step alone where the entry shares its time. Agenda's add
  /// buttons create at the first step free of every entry where it is true, and
  /// where it is false at the first step no entry shares, or where none does,
  /// the first sharing time only with entries [CalendarEditPolicy.mayOverlap]
  /// lets the create share; Month's long press does too, and reports
  /// [onCreateRefused] where no such step is left. The calendar checks no
  /// write of the host's, and [store] refuses none
  /// for sharing time: a host whose data forbids it refuses the write in its
  /// data source.
  ///
  /// A policy not `==` to the last one given cancels a move or a resize in
  /// flight, which then requests nothing, and ends a create range in flight,
  /// which then creates nothing: a host passes a policy whose class defines
  /// value equality, or the same instance in each build.
  final CalendarEditPolicy<T>? editPolicy;

  /// The resources each create the calendar reports books: Week's and
  /// Day's create drags and step presses, Agenda's add buttons, Month's
  /// long press and [CalendarController.createOn] test their steps with a
  /// candidate of them ([CalendarOverlapCandidate.resources]) and report
  /// them as [CalendarCreateDetails.resources]. Under
  /// [CalendarEditPolicy.refusesOverlapsByResource] only entries booked on
  /// one of them hold a create's step. Read as given, so a host replaces
  /// the set rather than changing it; none by default.
  final Set<CalendarResource> createResources;

  /// Whether a create on a whole day, Month's long press and
  /// [CalendarController.createOn], reports an all-day create over the day
  /// rather than a step: from the day's start to the next day's start, as
  /// a create across Week's strip picks one, booking [createResources].
  /// Where the earliest start [editPolicy] gives the day
  /// ([CalendarEditPolicy.earliestStartOn]) is after the day's start, it
  /// reports [onCreateRefused] instead. Such a create asks neither the
  /// entries on the day, the overlap rules nor the booking rules, as a
  /// create across the strip asks none of them. False by default.
  final bool dayCreatesAllDay;

  /// The search [CalendarController.searchSlots] asks, read at each call,
  /// such as a host's own asking a server; null, the default, asks a
  /// [CalendarStoreSlotSearch] made for each call over [store], the rules a
  /// create asks ([editPolicy] in the store's hours and steps of
  /// [snapMinutes], or of [slotMinutes] where it is null) and the
  /// calendar's clock: the time [clock] read at the start of the minute,
  /// and the day it marks as today.
  final CalendarSlotSearch? slotSearch;

  /// The weekdays the calendar shows, and the one its weeks start on. A
  /// change moves a selected day it hides to the nearest shown one.
  final CalendarWeekdaySet weekdays;

  /// The length of one slot of Week's and Day's grids, in minutes, from
  /// one line across the days to the next: one of
  /// [CalendarDates.slotMinuteChoices], or the build throws an
  /// [ArgumentError], in every build. The store's hours start and end on
  /// its grid, or the build throws an [ArgumentError] naming
  /// `store.hours`.
  final int slotMinutes;

  /// The length of one step, in minutes, the time the calendar's gestures
  /// snap to and its creates last where the user does not size them; null
  /// for [slotMinutes]. One of [CalendarDates.slotMinuteChoices] that
  /// divides [slotMinutes], or the build throws an [ArgumentError], in
  /// every build.
  final int? snapMinutes;

  /// The format the calendar writes times of day in: Week's and Day's
  /// hour labels and landing label, Agenda's times, Month's banners and
  /// chips, and the times the entry builders write
  /// ([CalendarBlockDetails.hourLabelFormat],
  /// [CalendarChipDetails.hourLabelFormat]).
  final CalendarHourLabelFormat hourLabelFormat;

  /// How Month lays out a week whose chips its share of the height does
  /// not hold.
  final CalendarMonthLayout monthLayout;

  /// Reads the current time, which the calendar reads when first built and
  /// again at the start of each minute; null reads [DateTime.now]. A
  /// reading is taken on the clock of [store]'s zone, the same instant, or
  /// with no zone as its local time, so the day it marks is that clock's.
  ///
  /// A new function is read at once, and the next minute is timed from
  /// its reading. The reading replaces the time the calendar holds where
  /// it marks another today, lies in another minute or gives another
  /// [CalendarNow.timeOnToday], so a closure written in the host's build,
  /// a new function at each build, does not give the views a new time at
  /// each build.
  final DateTime Function()? clock;

  /// The day the calendar marks as today and opens on, read by its year,
  /// month and day, so a UTC today names the same date, which the calendar
  /// takes on the clock of [store]'s zone; null marks the day [clock] reads
  /// on that clock, the local one with no zone, moving at its midnight.
  final DateTime? today;

  /// Draws Week's and Day's blocks; null for the module's default.
  final CalendarBlockBuilder<T>? blockBuilder;

  /// Draws Month's chips and cards, and the bars of Week's and Day's
  /// all-day strip; null for the module's default.
  final CalendarChipBuilder<T>? chipBuilder;

  /// Draws Agenda's cards; null for the module's default.
  final CalendarCardBuilder<T>? cardBuilder;

  /// The height of [cardBuilder]'s card of an entry; null for the default
  /// card's.
  final double Function(CalendarShownEntry<T> entry)? cardExtentOf;

  /// Draws the header of each day in Agenda, keyed by its day, across the
  /// list's width; null for the module's default
  /// ([defaultCalendarAgendaHeaderBuilder]).
  final CalendarAgendaHeaderBuilder? agendaHeaderBuilder;

  /// The height of [agendaHeaderBuilder]'s header of a day; null for the
  /// default header's.
  final double Function(CalendarAgendaHeaderDetails details)?
  agendaHeaderExtentOf;

  /// The room, in logical pixels, Agenda keeps between a day's header and
  /// its first row; a day with no rows keeps none. 0 by default.
  final double agendaHeaderGap;

  /// Draws Agenda's add buttons; null for the module's default.
  final CalendarAddButtonBuilder? addButtonBuilder;

  /// Draws the views' loading states; null for the module's default.
  final CalendarLoadingBuilder? loadingBuilder;

  /// Draws the views' failure states; null for the module's default.
  final CalendarFailureBuilder? failureBuilder;

  /// The word naming an entry's kind in what a screen reader hears for its
  /// chip in Month; null leaves it out.
  final String? Function(CalendarEntry<T> entry)? entryKindOf;

  /// A tap on a block or a bar in Week or Day, or on a chip in Month, of an
  /// entry that is not pending and that the store holds; null reports
  /// nothing.
  final ValueChanged<CalendarEntryTapDetails<T>>? onEntryTap;

  /// A create the calendar's gestures picked, where [editable], as a
  /// [CalendarCreateDetails]: its range, the range a gesture picked in Week
  /// or Day, a gap's first free step in Agenda, the add button's, and a
  /// day's first free step in Month, a long press's; where its mark is on
  /// screen when it is reported, in global logical pixels
  /// ([CalendarCreateDetails.globalRect]); and whether the user chose its
  /// length ([CalendarCreateDetails.userChoseLength]), which only a drag in
  /// Week or Day does. The view marks the create, Week and Day its range,
  /// Agenda the gap's row and Month the day, until the future completes or
  /// fails, unless a later create in that view has moved the mark. Null
  /// reports nothing, and the mark clears at once. A failure of the
  /// function, whether it throws within the call or its future fails, is
  /// not caught: a host that handles one passes a function that does.
  final Future<void> Function(CalendarCreateDetails details)? onCreateRange;

  /// A move or a resize the gestures landed in Week or Day, where [editable],
  /// whose entry shows at the requested times, pending, until the future
  /// completes; the host writes it, or another entry in its place, to
  /// [store] ([CalendarStore.requestMove]), or lets it go. Null writes it
  /// to [store] and catches the write's failure, as a failed write shows
  /// the stored entry again; a host that wants to see failures passes its
  /// own function. Only the grid that made the request holds it: another
  /// view, or a grid built anew as a switch between Week and Day builds
  /// one, shows the store's entry meanwhile. A failure of the function,
  /// whether it throws within the call or its future fails, is not caught:
  /// a host that handles one passes a function that does. An occurrence's
  /// request carries its key on its entry and its requested entry
  /// (`CalendarEntry.occurrenceKey`); with no function, the calendar's own
  /// write moves that occurrence alone.
  final Future<void> Function(CalendarMoveRequest<T> request)? onMoveRequest;

  /// An edit request from an Agenda card, with the stored entry: a
  /// [cardBuilder] calling [CalendarCardDetails.onEdit] makes it; null
  /// reports nothing.
  final ValueChanged<CalendarEntry<T>>? onEditRequest;

  /// A delete request from an Agenda card, with the stored entry: a
  /// [cardBuilder] calling [CalendarCardDetails.onDelete] makes it; null
  /// reports nothing. The calendar deletes nothing itself.
  final ValueChanged<CalendarEntry<T>>? onDeleteRequest;

  /// A create the edit rules refuse, where [editable], reported in place
  /// of the create with the refusal ([CalendarCreateRefusal]): Month's long
  /// press, or [CalendarController.createOn], on a day whose slots the
  /// rules all refuse, as where the earliest start [editPolicy] gives it
  /// ([CalendarEditPolicy.earliestStartOn]) leaves no step of the store's
  /// hours, or the policy refuses each step's overlaps or its booking rules
  /// refuse each step; a create range in Week or Day let go where the
  /// policy refuses it, or its booking rules do when asked again; a press
  /// in Week or Day, held, or a precise pointer's moved, as a create's
  /// would be, on an empty step or strip cell the rules refuse; and
  /// Agenda's add button on a gap whose slot the booking rules refuse when
  /// asked again. No view opens a create the rules refuse. Null reports
  /// nothing.
  final ValueChanged<CalendarCreateRefusal>? onCreateRefused;

  /// A create [CalendarController.createOn] asked for on a day the store
  /// had not read, whose read then failed ([CalendarStore.readFailed]), in
  /// place of the create, with the day; null reports nothing.
  final ValueChanged<DateTime>? onCreateReadFailed;

  /// Whether the calendar builds a header; false builds none, whatever
  /// [headerBuilder], and in Week and Month no header card.
  final bool showsHeader;

  /// Builds the header in the built-in one's place, from what it shows and
  /// the actions it calls; null for [defaultCalendarHeaderBuilder]. A throw
  /// in it costs the header alone.
  final CalendarHeaderBuilder? headerBuilder;

  /// Lays out each view from its card and its body
  /// ([CalendarLayoutDetails]), the card coming with no room around it and
  /// no background; null for [defaultCalendarLayoutBuilder], which insets
  /// the card on a rounded panel. A throw in it costs the calendar's whole
  /// content.
  final CalendarLayoutBuilder? layoutBuilder;

  /// The room the calendar keeps at its bottom, in logical pixels, past
  /// the bottom inset of its [MediaQuery] ([MediaQuery.paddingOf]), which
  /// it keeps too: room for what a host lays over the calendar's bottom
  /// edge, such as a floating action button. Week's and Day's grid
  /// scrolls its last slot up past both, or where its slots stretch to
  /// its height ends them above both, and keeps the row counting the
  /// entries after the hours above both; Month's weeks share the height
  /// above both, which stays empty. Agenda's list, which runs on past
  /// every day it shows, lets its rows pass under them. Under Week's,
  /// Day's and Month's grids the [MediaQuery] reports no bottom inset, so
  /// a builder there pads by none again.
  final double bottomPadding;

  @override
  State<CalendarView<T>> createState() {
    return _CalendarViewState<T>();
  }
}

class _CalendarViewState<T> extends State<CalendarView<T>>
    with TickerProviderStateMixin
    implements CalendarCardHost {
  /// The host's controller, or one of this state's own, which [dispose]
  /// disposes. The view and the selected day live on it alone.
  late CalendarController _controller;
  late bool _ownsController;

  /// The views the state works from: [CalendarView.views], unmodifiable,
  /// or every view while [_viewsError] stands.
  List<CalendarViewKind> _views = CalendarViewKind.values;

  /// What [calendarViewsError] answers for [CalendarView.views], which the
  /// build throws.
  ArgumentError? _viewsError;

  /// The error the build throws for a [CalendarView.slotMinutes] that
  /// [CalendarDates.slotMinuteChoices] does not hold, or null.
  ArgumentError? get _slotMinutesError {
    final slotMinutes = widget.slotMinutes;
    if (CalendarDates.slotMinuteChoices.contains(slotMinutes)) {
      return null;
    }
    return ArgumentError.value(
      slotMinutes,
      "slotMinutes",
      "is not one of ${CalendarDates.slotMinuteChoices}",
    );
  }

  /// The error the build throws for a [CalendarView.snapMinutes] that
  /// [CalendarDates.slotMinuteChoices] does not hold or that does not
  /// divide [CalendarView.slotMinutes], or null.
  ArgumentError? get _snapMinutesError {
    final snapMinutes = widget.snapMinutes;
    if (snapMinutes == null) {
      return null;
    }
    if (!CalendarDates.slotMinuteChoices.contains(snapMinutes)) {
      return ArgumentError.value(
        snapMinutes,
        "snapMinutes",
        "is not one of ${CalendarDates.slotMinuteChoices}",
      );
    }
    if (widget.slotMinutes % snapMinutes != 0) {
      return ArgumentError.value(
        snapMinutes,
        "snapMinutes",
        "does not divide slotMinutes, ${widget.slotMinutes}",
      );
    }
    return null;
  }

  /// The length of one step: [CalendarView.snapMinutes], or
  /// [CalendarView.slotMinutes] where it is null.
  int get _snapMinutes {
    return widget.snapMinutes ?? widget.slotMinutes;
  }

  /// The error the build throws for a [CalendarView.bottomPadding] that is
  /// negative or not finite, or null.
  ArgumentError? get _bottomPaddingError {
    final padding = widget.bottomPadding;
    if (padding >= 0.0 && padding < double.infinity) {
      return null;
    }
    return ArgumentError.value(
      padding,
      "bottomPadding",
      "is not non-negative and finite",
    );
  }

  /// The error the build throws for a [CalendarView.agendaHeaderGap] that
  /// is negative or not finite, or null.
  ArgumentError? get _agendaHeaderGapError {
    final gap = widget.agendaHeaderGap;
    if (gap >= 0.0 && gap < double.infinity) {
      return null;
    }
    return ArgumentError.value(
      gap,
      "agendaHeaderGap",
      "is not non-negative and finite",
    );
  }

  /// The error the build throws for store hours ([CalendarStore.hours])
  /// off the grid of [CalendarView.slotMinutes], or null.
  ArgumentError? get _storeHoursError {
    final hours = widget.store.hours;
    if (hours.isOnSlotsOf(widget.slotMinutes)) {
      return null;
    }
    return ArgumentError.value(
      hours,
      "store.hours",
      "do not start and end on the grid of ${widget.slotMinutes}-minute "
          "slots",
    );
  }

  /// The hours the views show and schedule in: the store's
  /// ([CalendarStore.hours]), which a build past [_storeHoursError] has on
  /// the grid of [CalendarView.slotMinutes].
  CalendarDayHours get _hours {
    return widget.store.hours;
  }

  /// The store's hours as this state last took them, which
  /// [_handleStoreChange] compares a notify's hours with.
  late CalendarDayHours _storeHours;

  /// The store's zone as this state last took it ([_takeZone]), on whose
  /// clock every day the state holds or reports starts ([_dayIn]) and the
  /// clock is read ([_nowAt]); null for the device's.
  Location? _storeZone;

  /// The calendar's one clock: the time read at the start of each minute
  /// and the day marked as today, which the views follow and the policy
  /// is asked at ([_nowAt]).
  late final _CalendarNowNotifier _now;

  /// Fires at the start of the next minute, to read the clock again.
  Timer? _minuteTimer;

  /// The policy the calendar takes where [CalendarView.editPolicy] is null.
  late final UnrestrictedEditPolicy<T> _unrestricted =
      UnrestrictedEditPolicy<T>();

  CalendarEditPolicy<T> get _policy {
    return widget.editPolicy ?? _unrestricted;
  }

  /// The rules [_takeRules] last gave, made at its first call and at its
  /// first after a reassemble; a call that throws leaves them.
  CalendarEditRules<T>? _madeRules;

  /// Takes the rules the build checks and a create asks: [_policy] in
  /// [_hours] and slots of the step ([_snapMinutes]), made again only for
  /// a policy not `==` to the last ([CalendarEditRules.updated]). Throws
  /// their [ArgumentError] for a policy whose day limit is under 1, or for
  /// hours off the grid between a set of them and the next build.
  CalendarEditRules<T> _takeRules() {
    final made = _madeRules;
    return _madeRules = made == null
        ? CalendarEditRules<T>(
            policy: _policy,
            hours: _hours,
            slotMinutes: _snapMinutes,
          )
        : made.updated(
            policy: _policy,
            hours: _hours,
            slotMinutes: _snapMinutes,
          );
  }

  /// The month grid of the selected day.
  late CalendarMonthGrid _grid;

  /// The calendar card's fold, browse and month picker. Only Agenda and
  /// Day show the card; Week and Month keep it as it is for them, the
  /// header card showing its month picker. This state runs each of its
  /// events in [_event] ([runCardEvent]) and listens to it not at all.
  late final CalendarCardController _card;

  /// Resolves the theme the state draws and animates its own parts with,
  /// and the one it puts above the views ([_resolveTheme]).
  final CalendarThemeResolver _themes = CalendarThemeResolver();

  /// The theme [_themes] last resolved.
  CalendarThemeData get _theme {
    return _themes.theme;
  }

  /// The key of the header, the cards and the views, under the optional
  /// [Material] and [CalendarTheme], so a resolve that adds or drops one
  /// keeps the views' state.
  final GlobalKey _contentKey = GlobalKey();

  /// The range this state last asked a store to show, and that store.
  _Range? _askedRange;
  CalendarStore<T>? _askedStore;

  /// Whether a lifecycle change left the store's range to ask after the
  /// frame.
  bool _askPending = false;

  /// The create [CalendarController.createOn] asked for on a day the store
  /// had not read, which waits for the day's read
  /// ([_answerWaitingCreate]), and the future it returned; null while none
  /// waits.
  ({DateTime day, Rect globalRect, Completer<void> done})? _waitingCreate;

  CalendarViewKind get _view {
    return _controller._view!;
  }

  DateTime get _day {
    return _controller._selectedDay!;
  }

  DateTime Function() get _clock {
    return widget.clock ?? DateTime.now;
  }

  @override
  void initState() {
    super.initState();
    _takeViews();
    _storeZone = widget.store.zone;
    _now = _CalendarNowNotifier(_nowAt(_clock()));
    final host = widget.controller;
    _ownsController = host == null;
    // Before the bind, which can read what the card holds
    // ([_showsSelectedDay]).
    _card = CalendarCardController(
      vsync: this,
      host: this,
      headerSelects: true,
    );
    _bind(host ?? CalendarController(), shown: null);
    _scheduleMinute(_now.value.time);
    _storeHours = widget.store.hours;
    // Before any view's, which the views build after this, so at a notify
    // a view that takes a new zone reads the clock this state retook.
    widget.store.addListener(_handleStoreChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveTheme();
  }

  @override
  void reassemble() {
    _themes.reset();
    // A reload can change what a getter of the policy answers while the
    // policy stays `==` to itself, which [CalendarEditRules.updated] would
    // not read again.
    _madeRules = null;
    super.reassemble();
    _resolveTheme();
  }

  @override
  void didUpdateWidget(CalendarView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.clock != oldWidget.clock) {
      _minuteTimer?.cancel();
      final next = _nowAt(_clock());
      if (!_readsAlike(next, _now.value)) {
        _now.value = next;
      }
      _scheduleMinute(next.time);
    } else if (widget.today != oldWidget.today) {
      _now.value = _nowAt(_now.value.time);
    }
    final viewsChanged = !listEquals(widget.views, oldWidget.views);
    if (viewsChanged) {
      _takeViews();
    }
    if (widget.controller != oldWidget.controller) {
      _swapController();
    }
    if (viewsChanged && !_views.contains(_view)) {
      _noteLifecycle();
      _writeView(
        _ownsController
            ? calendarOpeningView(_views, _view)
            : _listedView(_view),
      );
    }
    final weekdaysChanged = widget.weekdays != oldWidget.weekdays;
    if (weekdaysChanged) {
      _noteLifecycle();
      final day = CalendarDates.shownDayNear(_day, widget.weekdays);
      _controller._selectedDay = day;
      _grid = CalendarMonthGrid.of(day, weekdays: widget.weekdays);
      // The card keys its week strip by its weekdays, so a new strip opens.
      _card.endStripBrowse();
    }
    if (widget.store != oldWidget.store) {
      _endWaitingCreate();
      // Before the views' own updates, which run in the build after this.
      oldWidget.store.removeListener(_handleStoreChange);
      widget.store.addListener(_handleStoreChange);
      _storeHours = widget.store.hours;
      final zone = widget.store.zone;
      if (zone != _storeZone) {
        _takeZone(zone);
      }
    }
    if (viewsChanged || weekdaysChanged || widget.store != oldWidget.store) {
      _scheduleAsk();
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_handleStoreChange);
    _endWaitingCreate();
    _minuteTimer?.cancel();
    _noteLifecycle();
    _controller._detach(this);
    if (_ownsController) {
      _controller.dispose();
    }
    _card.dispose();
    // The views listening to it have unmounted by now: an element's
    // children unmount before it does.
    _now.dispose();
    super.dispose();
  }

  /// Takes [CalendarView.views]: its error, and the list the state works
  /// from, the default list while the error stands, so the controller, the
  /// clock and the store's range stay those of the default list.
  void _takeViews() {
    final error = calendarViewsError(widget.views);
    _viewsError = error;
    if (error != null) {
      _views = CalendarViewKind.values;
    } else if (!listEquals(_views, widget.views)) {
      _views = List<CalendarViewKind>.unmodifiable(widget.views);
    }
  }

  /// Binds [controller] and applies its view and day, or where it names
  /// none, the view and day [shown] holds, and with nothing shown yet,
  /// the first listed view and today's nearest shown day. Writes the range
  /// this state last asked, which a controller swapped in reads at once,
  /// and asks the store for the range after the frame.
  void _bind(
    CalendarController controller, {
    required ({CalendarViewKind view, DateTime day})? shown,
  }) {
    if (!_ownsController) {
      controller._noteLifecycle();
    }
    controller._attach(this);
    _controller = controller;
    final named = controller._view;
    final CalendarViewKind view;
    if (named == null) {
      view = calendarOpeningView(_views, shown?.view);
    } else if (_ownsController) {
      view = calendarOpeningView(_views, named);
    } else {
      view = _listedView(named);
    }
    final day = CalendarDates.shownDayNear(
      _dayIn(controller._selectedDay ?? shown?.day ?? _now.value.today),
      widget.weekdays,
    );
    controller._visibleRange = _askedRange;
    if (shown == null) {
      controller._view = view;
      controller._selectedDay = day;
      _grid = CalendarMonthGrid.of(day, weekdays: widget.weekdays);
    } else {
      controller._view = shown.view;
      controller._selectedDay = shown.day;
      _writeDay(day);
      if (view != shown.view) {
        _writeView(view);
      }
    }
    _scheduleAsk();
  }

  /// Takes [CalendarView.controller] in place of the one bound: a new
  /// host's, or, where the host's went, one of this state's own holding
  /// what the host's held. Disposes a controller of this state's own that
  /// it replaces, and ends the wait of a create the old one asked for.
  void _swapController() {
    _endWaitingCreate();
    final old = _controller;
    final shown = (view: _view, day: _day);
    _noteLifecycle();
    old._detach(this);
    final host = widget.controller;
    final next = host ?? CalendarController._copyOf(old);
    if (_ownsController) {
      old.dispose();
    }
    _ownsController = host == null;
    _bind(next, shown: shown);
  }

  /// Switches to an own copy of [shared], which another state's bind took,
  /// holding what it holds, ending the wait of a create [shared] asked for;
  /// after the frame, where this state is still mounted, reports the
  /// shared controller in a debug build and builds again on the copy.
  void _takeCopyOf(CalendarController shared) {
    _endWaitingCreate();
    final copy = CalendarController._copyOf(shared);
    copy._binding = this;
    _controller = copy;
    _ownsController = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      assert(() {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: FlutterError.fromParts(<DiagnosticsNode>[
              ErrorSummary(
                "A CalendarController was given to two "
                "CalendarViews.",
              ),
              ErrorDescription(
                "A controller serves one CalendarView at a time. It now "
                "serves the CalendarView built last, and the other one goes "
                "on with a copy of it that its host cannot reach.",
              ),
              ErrorHint("Give each CalendarView its own controller."),
            ]),
            library: "widgets_extended calendar",
          ),
        );
        return true;
      }());
      setState(() {});
    });
  }

  /// Notes, before a lifecycle change writes the host's controller, what
  /// its getters read, so it notifies once after the frame where they then
  /// read otherwise. A controller of this state's own has no listener
  /// outside it.
  void _noteLifecycle() {
    if (!_ownsController) {
      _controller._noteLifecycle();
    }
  }

  /// [view], where [_views] lists it; otherwise the first view [_views]
  /// lists, after a debug build reports a [FlutterError] naming both.
  /// Nothing is thrown, so a debug build goes on as a release build does.
  CalendarViewKind _listedView(CalendarViewKind view) {
    assert(() {
      if (!_views.contains(view)) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: FlutterError.fromParts(<DiagnosticsNode>[
              ErrorSummary(
                "A CalendarView's controller holds a view that "
                "its views do not list.",
              ),
              ErrorDescription(
                "The controller holds ${view.name}, and views lists "
                "${_views.map((kind) => kind.name).join(", ")}.",
              ),
              ErrorHint(
                "The CalendarView shows ${_views.first.name}, the first view "
                "views lists. Set the controller to a listed view before "
                "building the CalendarView with views that drop its view.",
              ),
            ]),
            library: "widgets_extended calendar",
          ),
        );
      }
      return true;
    }());
    return calendarOpeningView(_views, view);
  }

  /// Builds again where a notify of the store brings other hours, which
  /// the views take from this state's build, or another zone, which it
  /// takes first ([_takeZone]). The views follow the store's entries, load
  /// state and zone themselves, so any other notify builds nothing here.
  /// Then answers a create waiting for its day's read
  /// ([_answerWaitingCreate]).
  void _handleStoreChange() {
    final hours = widget.store.hours;
    final zone = widget.store.zone;
    if (hours != _storeHours || zone != _storeZone) {
      if (zone != _storeZone) {
        _takeZone(zone);
      }
      setState(() {
        _storeHours = hours;
      });
    }
    _answerWaitingCreate();
  }

  /// Answers [_waitingCreate] where the store has read its day: reports
  /// the create [_openCreateFlow] reports there now, and completes the
  /// wait's future with that create's, or with the error that call throws.
  /// Where the day's read has failed, reports
  /// [CalendarView.onCreateReadFailed] instead, completing the future.
  /// While the day is neither, the create waits on.
  void _answerWaitingCreate() {
    final waiting = _waitingCreate;
    if (waiting == null) {
      return;
    }
    final store = widget.store;
    final day = waiting.day;
    if (store.isRead(day)) {
      _waitingCreate = null;
      waiting.done.complete(
        Future<void>.sync(() {
          return _openCreateFlow(day, waiting.globalRect, afterNow: true);
        }),
      );
    } else if (store.readFailed(day)) {
      _waitingCreate = null;
      waiting.done.complete();
      widget.onCreateReadFailed?.call(day);
    }
  }

  /// Ends the wait of [_waitingCreate], reporting nothing, and completes
  /// its future.
  void _endWaitingCreate() {
    final waiting = _waitingCreate;
    if (waiting == null) {
      return;
    }
    _waitingCreate = null;
    waiting.done.complete();
  }

  /// Takes [zone], the store's new zone: ends the wait of a create on a
  /// day of the old clock ([_endWaitingCreate]); keeps the selected date
  /// and the card's browsed one, each now the start of that date on the
  /// new clock ([_dayIn]); reads the held time on the new clock, which
  /// moves today to the new clock's date; and asks the store for the range
  /// after the frame. Its controller notifies once after the frame, as its
  /// selected day and range read otherwise ([_noteLifecycle]). The clock
  /// notifies whether or not the new reading is `==` to the old
  /// ([_CalendarNowNotifier.retake]), as [CalendarNow] compares instants,
  /// and two zones can read the same instants on different dates.
  void _takeZone(Location? zone) {
    _endWaitingCreate();
    _noteLifecycle();
    _storeZone = zone;
    _controller._selectedDay = _dayIn(_day);
    _card.retakeBrowse();
    _now.retake(_nowAt(CalendarDates.inZone(_now.value.time, zone: zone)));
    _scheduleAsk();
  }

  /// The start of [day]'s date, read by its year, month and day, on the
  /// clock of the store's zone: a `TZDateTime` of the zone, or a local
  /// midnight with none. Every day entering the state passes through it,
  /// so the days it holds compare with one another by `==`.
  DateTime _dayIn(DateTime day) {
    return CalendarDates.dateOfDayNumber(
      CalendarDates.dayNumber(day),
      zone: _storeZone,
    );
  }

  /// The clock reading [time], taken on the clock of the store's zone, or
  /// with none as the device's local time, whatever clock [time] carries
  /// ([CalendarDates.inZone]), on the day the calendar marks as today:
  /// [CalendarView.today], or with none that reading's day.
  CalendarNow _nowAt(DateTime time) {
    final zoned = CalendarDates.inZone(time, zone: _storeZone);
    return CalendarNow(time: zoned, today: widget.today ?? zoned);
  }

  /// Whether [next], a reading of a new [CalendarView.clock], leaves
  /// [held], the time the calendar holds, current: it marks the same
  /// today, lies in the same minute and gives the same
  /// [CalendarNow.timeOnToday], which is all the views and the built-in
  /// policies read of a [CalendarNow]. A closure written in the host's
  /// build is a new function at each build; keeping [held] for its reading
  /// gives the views no new [CalendarNow] to ask the policy at.
  static bool _readsAlike(CalendarNow next, CalendarNow held) {
    return next.today == held.today &&
        next.timeOnToday == held.timeOnToday &&
        _minuteStartOf(next.time) == _minuteStartOf(held.time);
  }

  /// The instant [time]'s minute starts at: [time] less its seconds and
  /// their fractions.
  static DateTime _minuteStartOf(DateTime time) {
    return time.subtract(
      Duration(
        seconds: time.second,
        milliseconds: time.millisecond,
        microseconds: time.microsecond,
      ),
    );
  }

  /// Reads the clock again at the start of the minute after [now], and
  /// from then on at the start of each. The views follow [_now]
  /// themselves; a minute that marks another day as today builds this
  /// state again too, for the calendar card, its strips and the month
  /// picker, which take today as a value.
  void _scheduleMinute(DateTime now) {
    final intoMinute = Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
      microseconds: now.microsecond,
    );
    _minuteTimer = Timer(const Duration(minutes: 1) - intoMinute, () {
      final last = _now.value;
      final next = _nowAt(_clock());
      _now.value = next;
      if (next.today != last.today) {
        setState(() {});
      }
      _scheduleMinute(next.time);
    });
  }

  /// Resolves the theme the views draw with, and whether a [Material] goes
  /// above them ([CalendarThemeResolver.resolve]). Gives the card the
  /// theme's motion.
  void _resolveTheme() {
    _themes.resolve(context);
    _card.setMotion(_theme.motionDuration, _theme.motionCurve);
  }

  /// The range of days the calendar asks the store to show: the month
  /// grid's in Agenda and Month, the selected day's week in Week, and the
  /// shown days of that week in Day, so a step within it reads nothing.
  _Range _rangeOf() {
    final weekdays = widget.weekdays;
    switch (_view) {
      case CalendarViewKind.agenda:
      case CalendarViewKind.month:
        return (first: _dayIn(_grid.firstDay), last: _dayIn(_grid.lastDay));
      case CalendarViewKind.week:
        final first = weekdays.weekStartOf(_day);
        return (
          first: first,
          last: CalendarDates.addDays(first, DateTime.daysPerWeek - 1),
        );
      case CalendarViewKind.day:
        final days = CalendarDates.shownDaysOfWeek(_day, weekdays);
        return (first: days.first, last: days.last);
    }
  }

  /// Asks the store to show [_rangeOf], where the range moved or the
  /// store is new, writing the range to the controller first, so a store
  /// listener that moves the selection from inside the store's `show`
  /// writes the later range last.
  void _showRange() {
    final range = _rangeOf();
    final store = widget.store;
    if (range == _askedRange && identical(store, _askedStore)) {
      return;
    }
    _askedRange = range;
    _askedStore = store;
    _controller._visibleRange = range;
    store.show(range.first, range.last);
  }

  /// Asks the store for the range after the frame, when no build runs: a
  /// store notifies inside `show`, where a listener outside the element
  /// being built may not mark itself to build.
  void _scheduleAsk() {
    if (_askPending) {
      return;
    }
    _askPending = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _askPendingRange();
    });
  }

  /// The ask a lifecycle change left pending, which the controller's
  /// after-the-frame notify runs first, so its listeners read the range.
  /// A state unmounted meanwhile asks nothing.
  void _askPendingRange() {
    if (!_askPending || !mounted) {
      return;
    }
    _askPending = false;
    _showRange();
  }

  /// Runs an event's [change], asks the store for the range at once, and
  /// notifies the controller once where its view, selected day, range or
  /// [CalendarController.showsSelectedDay] changed.
  void _event(VoidCallback change) {
    final controller = _controller;
    final before = controller._observed;
    setState(change);
    _showRange();
    if (_controller._observed != before) {
      _controller._notifyEvent();
    }
  }

  /// Selects [day], a shown day, leaving the card's browse and moving the
  /// month grid to its month.
  void _writeDay(DateTime day) {
    if (day == _day) {
      return;
    }
    _controller._selectedDay = day;
    _card.forgetBrowse();
    if (!_grid.contains(day)) {
      _grid = CalendarMonthGrid.of(day, weekdays: widget.weekdays);
    }
  }

  /// Shows [view], leaving the calendar card's fold and browse and the
  /// month picker as they are.
  void _writeView(CalendarViewKind view) {
    _controller._view = view;
  }

  void _select(DateTime day) {
    final selected = _dayIn(day);
    if (selected == _day) {
      return;
    }
    _event(() {
      _writeDay(selected);
    });
  }

  /// A host's set of the selected day.
  void _selectDay(DateTime day) {
    _select(CalendarDates.shownDayNear(_dayIn(day), widget.weekdays));
  }

  /// A menu pick, a header's [CalendarHeaderDetails.onSelectView] or a
  /// host's set of the view: [view] must be listed. A pick of the view
  /// shown changes nothing, and so notifies nothing.
  void _selectView(CalendarViewKind view) {
    assert(
      _views.contains(view),
      "CalendarView lists ${_views.map((kind) => kind.name).join(", ")}, "
      "not ${view.name}.",
    );
    _event(() {
      _writeView(calendarOpeningView(_views, view));
    });
  }

  /// A host's goTo, one event: closes the month picker; then where [day]'s
  /// nearest shown day is selected, brings the card or the strip a drag or
  /// a chevron moved back to it, and otherwise selects it.
  void _goTo(DateTime day) {
    final target = CalendarDates.shownDayNear(_dayIn(day), widget.weekdays);
    final closesPicker = _card.picksMonth;
    final browsed = _card.browsedDay != null;
    if (!closesPicker && !browsed && target == _day) {
      return;
    }
    _event(() {
      _card.hidePicker();
      if (target != _day) {
        _writeDay(target);
      } else if (browsed) {
        _card.recall();
      }
    });
    if (closesPicker) {
      _card.followPicker();
    }
  }

  /// Month's tap on [day]: opens it in Day where [_views] lists Day, with
  /// one notify, and otherwise selects it.
  void _openDay(DateTime day) {
    if (!_views.contains(CalendarViewKind.day)) {
      _select(day);
      return;
    }
    final opened = _dayIn(day);
    _event(() {
      _writeDay(opened);
      _writeView(CalendarViewKind.day);
    });
  }

  /// [CalendarController.showsSelectedDay] of this calendar: false while
  /// the month picker shows.
  bool get _showsSelectedDay {
    return !_card.picksMonth && _browseHoldsSelectedDay;
  }

  /// Whether the calendar card or the week strip, as a slide, a chevron or
  /// a drag left it, holds the selected day, whether the month picker shows
  /// over it or not; true in Week and Month, which show no card.
  bool get _browseHoldsSelectedDay {
    return !_showsCalendarCard || _card.holdsSelectedDay;
  }

  CalendarStepUnit get _stepUnit {
    if (_card.picksMonth) {
      return CalendarStepUnit.year;
    }
    switch (_view) {
      case CalendarViewKind.agenda:
        return _card.stepUnit;
      case CalendarViewKind.month:
        return CalendarStepUnit.month;
      case CalendarViewKind.week:
        return CalendarStepUnit.week;
      case CalendarViewKind.day:
        return CalendarStepUnit.day;
    }
  }

  /// Steps by [_stepUnit] over the shown weekdays: a day step skips the
  /// hidden ones, and a month step keeps the day of the month where it can
  /// and takes the nearest shown day of that month where it lands on a
  /// hidden one. A year step and Agenda's steps are the calendar card's
  /// ([CalendarCardController.step]): a year step moves the month picker
  /// alone, and a month step in Agenda the calendar card alone.
  void _step(int direction) {
    final unit = _stepUnit;
    if (unit == CalendarStepUnit.year || _view == CalendarViewKind.agenda) {
      _card.step(direction);
      return;
    }
    final weekdays = widget.weekdays;
    switch (unit) {
      case CalendarStepUnit.day:
        _select(CalendarDates.nextShownDay(_day, direction, weekdays));
      case CalendarStepUnit.week:
        _select(CalendarDates.addDays(_day, DateTime.daysPerWeek * direction));
      case CalendarStepUnit.month:
        _select(
          CalendarDates.shownDayNear(
            CalendarDates.addMonths(_day, direction),
            weekdays,
          ),
        );
      case CalendarStepUnit.year:
        break;
    }
  }

  void _stepBack() {
    _step(-1);
  }

  void _stepOn() {
    _step(1);
  }

  void _openMonthPicker() {
    _card.openPicker();
  }

  void _closeMonthPicker() {
    _card.closePicker();
  }

  /// Selects the day of [month] a month step from the selected day would.
  /// The month picker stays open, filling [month].
  void _pickMonth(DateTime month) {
    _card.pickMonth(month);
  }

  bool get _showsCalendarCard {
    return _view == CalendarViewKind.agenda || _view == CalendarViewKind.day;
  }

  @override
  DateTime get cardSelectedDay {
    return _day;
  }

  @override
  DateTime get cardToday {
    return _now.value.today;
  }

  @override
  CalendarWeekdaySet get cardWeekdays {
    return widget.weekdays;
  }

  @override
  DateTime? get cardBrowseFrom {
    return null;
  }

  @override
  DateTime cardDayIn(DateTime day) {
    return _dayIn(day);
  }

  @override
  bool selectCardDay(DateTime day) {
    _select(day);
    return true;
  }

  @override
  void runCardEvent(VoidCallback change) {
    _event(change);
  }

  void _setCollapsed(bool collapsed) {
    if (collapsed == _card.folded || !_showsCalendarCard) {
      return;
    }
    _card.settle(collapsed);
  }

  /// In Day, a drag that scrolls the grid's content up folds the month
  /// into its week, as a scroll of Agenda's list does.
  bool _handleGridScroll(ScrollNotification notification) {
    if (_view == CalendarViewKind.day &&
        notification.metrics.axis == Axis.vertical &&
        notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        (notification.scrollDelta ?? 0.0) > 0.0) {
      _setCollapsed(true);
    }
    return false;
  }

  /// A drag that moves the list's content up folds the month into its
  /// week; the list runs on both ways, so a downward drag on the folded
  /// strip unfolds it. Only drags count, so the scroll that brings a
  /// selected day to the list's top folds nothing. Overscroll counts as
  /// well.
  bool _handleListScroll(ScrollNotification notification) {
    if (notification.depth != 0) {
      return false;
    }
    final double delta;
    if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      delta = notification.scrollDelta ?? 0.0;
    } else if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      delta = notification.overscroll;
    } else {
      return false;
    }
    if (delta > 0.0) {
      _setCollapsed(true);
    }
    return false;
  }

  /// [CalendarView.onCreateRange]'s future for [details], a throw within
  /// the call failing it, so a view that marks the create clears the mark.
  Future<void> _createRange(CalendarCreateDetails details) {
    final onCreateRange = widget.onCreateRange;
    if (onCreateRange == null) {
      return Future<void>.value();
    }
    return Future<void>.sync(() {
      return onCreateRange(details);
    });
  }

  /// The write of a move or a resize no [CalendarView.onMoveRequest]
  /// takes: [request]'s requested entry written to the store
  /// ([CalendarStore.requestMove]), its failure caught, whether it throws
  /// within the call or its future fails, as a failed write shows the
  /// stored entry again.
  Future<void> _writeMove(CalendarMoveRequest<T> request) {
    return Future<CalendarEntry<T>>.sync(() {
      return widget.store.requestMove(request.requested);
    }).then<void>((_) {}, onError: (Object error) {});
  }

  void _requestEdit(CalendarEditRequestDetails<T> details) {
    widget.onEditRequest?.call(details.entry);
  }

  void _requestDelete(CalendarDeleteRequestDetails<T> details) {
    widget.onDeleteRequest?.call(details.entry);
  }

  /// [CalendarController.createOn]: ends the wait of an earlier create,
  /// then reports a create on [day] as [_openCreateFlow] reports one,
  /// after the current time where [day] is today, with [_createRange]'s
  /// future, or null where it reports a refusal. Where the store has not
  /// read [day], it asks the store to read it, and leaves the create
  /// waiting for the read ([_waitingCreate]), returning the wait's future;
  /// or where the read fails within the call, reports
  /// [CalendarView.onCreateReadFailed] and returns null. It selects
  /// nothing and marks nothing.
  Future<void>? _createOnRequest(DateTime day, Rect globalRect) {
    _endWaitingCreate();
    final shown = _dayIn(day);
    final store = widget.store;
    if (!store.isRead(shown)) {
      // A retry ends the day's failed mark, so a failure of its new read
      // marks the day again, where a prefetch would leave the mark on it
      // through the read ([CalendarStore.readFailed]).
      if (store.readFailed(shown)) {
        store.retry(shown, shown);
      } else {
        store.prefetch(shown, shown);
      }
      if (!store.isRead(shown)) {
        if (store.readFailed(shown)) {
          widget.onCreateReadFailed?.call(shown);
          return null;
        }
        final done = Completer<void>();
        _waitingCreate = (day: shown, globalRect: globalRect, done: done);
        return done.future;
      }
    }
    return _openCreateFlow(shown, globalRect, afterNow: true);
  }

  /// [CalendarController.searchSlots]: [CalendarView.slotSearch]'s answer to
  /// [query], or where it is null that of a [CalendarStoreSlotSearch] made
  /// for this call over the store, the rules a create asks ([_takeRules])
  /// and the clock ([_now]), whose value it reads at each of the search's
  /// rounds, after this state leaves the tree too. A throw of [_takeRules]
  /// fails the future. It holds nothing of the search.
  Future<List<CalendarSlot>> _searchSlots(CalendarSlotQuery query) {
    final search = widget.slotSearch;
    if (search != null) {
      return search.searchSlots(query);
    }
    final CalendarEditRules<T> rules;
    try {
      rules = _takeRules();
    } on Object catch (error, stackTrace) {
      return Future<List<CalendarSlot>>.error(error, stackTrace);
    }
    final now = _now;
    return CalendarStoreSlotSearch<T>(
      reader: widget.store,
      rules: rules,
      now: () {
        return now.value;
      },
    ).searchSlots(query);
  }

  /// Reports the create on [day] the rules of the moment give it
  /// (`dayCreateOf`), not before the current time where [afterNow], over
  /// the entries the store shows on it, booking
  /// [CalendarView.createResources] and reading the store as `booked`, all
  /// day where [CalendarView.dayCreatesAllDay]. It takes [globalRect] as
  /// its rect and returns [_createRange]'s future for the create, whose
  /// details carry those resources and the warnings the booking rules
  /// answer for it. Where the rules admit none, it reports their refusal
  /// through [CalendarView.onCreateRefused] instead and returns null. A
  /// throw of the rules' answer goes through.
  Future<void>? _openCreateFlow(
    DateTime day,
    Rect globalRect, {
    bool afterNow = false,
  }) {
    final asked = dayCreateOf(
      _takeRules(),
      day,
      _now.value,
      store: widget.store,
      globalRect: globalRect,
      allDay: widget.dayCreatesAllDay,
      notBeforeNow: afterNow,
      resources: widget.createResources,
    );
    switch (asked) {
      case DayCreateRefused(:final refusal):
        widget.onCreateRefused?.call(refusal);
        return null;
      case DayCreateAdmitted(:final details):
        return _createRange(details);
    }
  }

  CalendarHeaderDetails _headerDetails() {
    return CalendarHeaderDetails(
      view: _view,
      views: _views,
      day: (_showsCalendarCard ? _card.browsedDay : null) ?? _day,
      pickerYear: _card.picksMonth ? _card.pickerYear : null,
      stepUnit: _stepUnit,
      onPrevious: _stepBack,
      onNext: _stepOn,
      onSelectView: _selectView,
      onOpenPicker: _openMonthPicker,
      onClosePicker: _closeMonthPicker,
      onToday: _goToToday,
      canGoToToday: _canGoToToday,
    );
  }

  /// The header's Today: [_goTo] of the day the calendar marks as today.
  void _goToToday() {
    _goTo(_now.value.today);
  }

  /// [CalendarHeaderDetails.canGoToToday]: whether the selected day is not
  /// the shown day nearest today, or the card or the strip has moved off
  /// it. The month picker counts for neither, as it changes no day.
  bool get _canGoToToday {
    if (!_browseHoldsSelectedDay) {
      return true;
    }
    final target = CalendarDates.shownDayNear(
      _dayIn(_now.value.today),
      widget.weekdays,
    );
    return CalendarDates.dayNumber(target) != CalendarDates.dayNumber(_day);
  }

  /// The header in its place, built in a [Builder] there, so a throw in
  /// [CalendarView.headerBuilder] builds an error widget in the header's
  /// place alone; null where [CalendarView.showsHeader] is false.
  Widget? _buildHeader() {
    if (!widget.showsHeader) {
      return null;
    }
    final details = _headerDetails();
    final builder = widget.headerBuilder ?? defaultCalendarHeaderBuilder;
    return Builder(
      builder: (context) {
        return builder(context, details);
      },
    );
  }

  /// The month picker, on the card's [CalendarCardController.pickerYear],
  /// filling the selected day's month and ringing today's.
  Widget _buildMonthPicker() {
    final today = _now.value.today;
    return MonthPicker(
      key: const ValueKey<String>("month-picker"),
      year: _card.pickerYear,
      selectedMonth: DateTime(_day.year, _day.month),
      currentMonth: DateTime(today.year, today.month),
      onSelectMonth: _pickMonth,
      onBrowse: _card.browseYear,
    );
  }

  Widget _buildCard(Widget? header) {
    return CalendarCard<T>(
      controller: _card,
      store: widget.store,
      month: _card.month,
      selectedDay: _day,
      today: _now.value.today,
      weekdays: widget.weekdays,
      header: header,
      buildPicker: _buildMonthPicker,
      onSelectDay: _select,
      paintsPanel: false,
    );
  }

  /// Week's and Month's card, or null where the calendar builds no
  /// [header].
  Widget? _buildHeaderCard(Widget? header) {
    if (header == null) {
      return null;
    }
    return CalendarHeaderCard(
      header: header,
      controller: _card,
      buildPicker: _buildMonthPicker,
    );
  }

  /// Agenda's day list, whose drags fold the calendar card.
  Widget _buildAgenda() {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleListScroll,
      child: DayList<T>(
        key: const ValueKey<String>("day-list"),
        store: widget.store,
        weekdays: widget.weekdays,
        hourLabelFormat: widget.hourLabelFormat,
        hours: _hours,
        // Agenda draws no slots: it schedules in steps.
        slotMinutes: _snapMinutes,
        editable: widget.editable,
        showsGapRows: widget.showsAgendaGapRows,
        editPolicy: _policy,
        createResources: widget.createResources,
        selectedDay: _day,
        now: _now,
        onTopDay: _select,
        onCreateRange: _createRange,
        onCreateRefused: widget.onCreateRefused,
        onEditRequest: _requestEdit,
        onDeleteRequest: _requestDelete,
        cardBuilder: widget.cardBuilder,
        cardExtentOf: widget.cardExtentOf,
        headerBuilder: widget.agendaHeaderBuilder,
        headerExtentOf: widget.agendaHeaderExtentOf,
        headerGap: widget.agendaHeaderGap,
        addButtonBuilder: widget.addButtonBuilder,
        loadingBuilder: widget.loadingBuilder,
        failureBuilder: widget.failureBuilder,
      ),
    );
  }

  /// The room Week's, Day's and Month's grids keep at their bottom: the
  /// bottom inset of the calendar's [MediaQuery] and
  /// [CalendarView.bottomPadding].
  double get _bottomRoom {
    return MediaQuery.paddingOf(context).bottom + widget.bottomPadding;
  }

  /// [grid] under a [MediaQuery] with no bottom inset, which [_bottomRoom]
  /// has taken.
  Widget _withoutBottomInset(Widget grid) {
    return MediaQuery.removePadding(
      context: context,
      removeBottom: true,
      child: grid,
    );
  }

  /// The timed grid of the selected day's week in Week, and of the
  /// selected day in Day. The grid builds in a builder on the controller,
  /// which a pinch's zoom rebuilds alone.
  Widget _buildTimed() {
    final view = _view;
    final range = _rangeOf();
    final week = view == CalendarViewKind.week;
    final firstDay = week ? range.first : _day;
    final dayCount = week ? DateTime.daysPerWeek : 1;
    final controller = _controller;
    final bottomRoom = _bottomRoom;
    final key = ValueKey<(CalendarViewKind, bool)>((
      view,
      dayCount > 1 && widget.weekdays.columns.length > 1,
    ));
    return NotificationListener<ScrollNotification>(
      onNotification: _handleGridScroll,
      child: _withoutBottomInset(
        ListenableBuilder(
          listenable: controller,
          builder: (context, child) {
            return TimedGrid<T>(
              // Each view builds its own grid, which opens scrolled to
              // its opening time, and so does a week of one shown
              // weekday, as a grid keeps one day column or more than
              // one.
              key: key,
              store: widget.store,
              firstDay: firstDay,
              dayCount: dayCount,
              selectedDay: _day,
              now: _now,
              onSelectDay: _select,
              onEntryTap: widget.onEntryTap,
              onCreateRange: _createRange,
              onCreateRefused: widget.onCreateRefused,
              onMoveRequest: widget.onMoveRequest ?? _writeMove,
              onZoom: (details) {
                controller.setZoom(
                  minSlotHeight: details.minSlotHeight,
                  minDayWidth: details.minDayWidth,
                );
              },
              editable: widget.editable,
              editPolicy: _policy,
              createResources: widget.createResources,
              weekdays: widget.weekdays,
              hours: _hours,
              slotMinutes: widget.slotMinutes,
              snapMinutes: widget.snapMinutes,
              hourLabelFormat: widget.hourLabelFormat,
              minDayWidth: controller.minDayWidth,
              minSlotHeight: controller.minSlotHeight,
              loadRange: range,
              // The week strip names Day's one day.
              showsDayHeader: week,
              blockBuilder: widget.blockBuilder,
              chipBuilder: widget.chipBuilder,
              loadingBuilder: widget.loadingBuilder,
              failureBuilder: widget.failureBuilder,
              bottomPadding: bottomRoom,
            );
          },
        ),
      ),
    );
  }

  /// On the surface colour across the full width and down to the bottom,
  /// the weekday letters and the month board, which builds in a builder on
  /// the controller, which a pinch's zoom rebuilds alone.
  Widget _buildMonth() {
    final controller = _controller;
    final bottomRoom = _bottomRoom;
    return ColoredBox(
      color: _theme.surface,
      child: _withoutBottomInset(
        ListenableBuilder(
          listenable: controller,
          builder: (context, child) {
            return MonthBoard<T>(
              key: const ValueKey<String>("month-board"),
              store: widget.store,
              grid: _grid,
              layout: widget.monthLayout,
              minDayWidth: controller.minDayWidth,
              weekScale: controller.monthWeekScale,
              hours: _hours,
              hourLabelFormat: widget.hourLabelFormat,
              selectedDay: _day,
              now: _now,
              onSelectDay: _select,
              onOpenDay: _openDay,
              editable: widget.editable,
              editPolicy: _policy,
              takeRules: widget.editable ? _takeRules : null,
              createResources: widget.createResources,
              createsAllDay: widget.dayCreatesAllDay,
              onCreateRange: _createRange,
              onCreateRefused: widget.onCreateRefused,
              onEntryTap: widget.onEntryTap,
              onZoom: (details) {
                controller.setZoom(
                  monthWeekScale: details.weekScale,
                  minDayWidth: details.minDayWidth,
                );
              },
              chipBuilder: widget.chipBuilder,
              loadingBuilder: widget.loadingBuilder,
              failureBuilder: widget.failureBuilder,
              entryKindOf: widget.entryKindOf,
              bottomPadding: bottomRoom,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _viewsError;
    if (error != null) {
      throw error;
    }
    final slotError = _slotMinutesError;
    if (slotError != null) {
      throw slotError;
    }
    final snapError = _snapMinutesError;
    if (snapError != null) {
      throw snapError;
    }
    final hoursError = _storeHoursError;
    if (hoursError != null) {
      throw hoursError;
    }
    _takeRules();
    final paddingError = _bottomPaddingError;
    if (paddingError != null) {
      throw paddingError;
    }
    final gapError = _agendaHeaderGapError;
    if (gapError != null) {
      throw gapError;
    }
    final header = _buildHeader();
    final view = _view;
    final CalendarLayoutDetails details;
    switch (view) {
      case CalendarViewKind.agenda:
        details = CalendarLayoutDetails(
          view: view,
          card: _buildCard(header),
          body: _buildAgenda(),
        );
      case CalendarViewKind.day:
        details = CalendarLayoutDetails(
          view: view,
          card: _buildCard(header),
          body: _buildTimed(),
        );
      case CalendarViewKind.week:
        details = CalendarLayoutDetails(
          view: view,
          card: _buildHeaderCard(header),
          body: _buildTimed(),
        );
      case CalendarViewKind.month:
        details = CalendarLayoutDetails(
          view: view,
          card: _buildHeaderCard(header),
          body: _buildMonth(),
        );
    }
    final layout = widget.layoutBuilder ?? defaultCalendarLayoutBuilder;
    Widget content = KeyedSubtree(
      key: _contentKey,
      // Built under the theme inserted below, which the layout reads.
      child: Builder(
        builder: (context) {
          return layout(context, details);
        },
      ),
    );
    final inserted = _themes.inserted;
    if (inserted != null) {
      content = CalendarTheme(data: inserted, child: content);
    }
    if (_themes.hasTheme && !_themes.hasMaterial) {
      content = Material(type: MaterialType.transparency, child: content);
    }
    return content;
  }
}

/// [_CalendarViewState]'s clock: a listenable [CalendarNow] whose [value]
/// setter, as a [ValueNotifier]'s, notifies only for a value not `==` to
/// the one it holds, and whose [retake] replaces and notifies always.
final class _CalendarNowNotifier extends ChangeNotifier
    implements ValueListenable<CalendarNow> {
  _CalendarNowNotifier(this._value);

  CalendarNow _value;

  @override
  CalendarNow get value {
    return _value;
  }

  set value(CalendarNow next) {
    if (next == _value) {
      return;
    }
    _value = next;
    notifyListeners();
  }

  /// Takes [next] and notifies, `==` to the held value or not, as a new
  /// zone's reading of the same instants on other dates is.
  void retake(CalendarNow next) {
    _value = next;
    notifyListeners();
  }
}
