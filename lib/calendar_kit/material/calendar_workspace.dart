/// The calendar kit's workspace: [CalendarWorkspace], the body of an app's
/// calendar screen, a `CalendarView` with the kit's settings sheet, entry
/// forms and delete confirmation, and [CalendarWorkspaceController], its
/// state that outlives a build.
library;

import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../foundation/calendar_entry_form_delegate.dart';
import '../foundation/calendar_entry_kind.dart';
import '../foundation/calendar_kit_entry_style.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_series_writes.dart';
import '../foundation/calendar_kit_theme_data.dart';
import '../foundation/calendar_settings.dart';
import 'calendar_edit_scope_choice.dart' show showCalendarKitEditScopeChoice;
import 'calendar_entry_form.dart'
    show
        CalendarEntryForm,
        showCalendarEntryCreateForm,
        showCalendarEntryDeleteConfirmation,
        showCalendarEntryDetails,
        showCalendarEntryEditForm,
        showCalendarKitSnackBar,
        showCalendarKitWriteFailure;
import 'calendar_kit_theme.dart'
    show calendarKitThemeBeforePlatform, calendarKitThemeOnPlatform;
import 'calendar_settings_sheet.dart'
    show CalendarSettingsSheet, showCalendarKitSettingsRoute;

/// The state of a [CalendarWorkspace] that outlives its builds: the store
/// of its entries, the calendar's controller, the zones the user added and
/// the settings, with the edit policy they give.
///
/// It notifies its listeners at a change of its [settings] and at nothing
/// else: the calendar's view, selected day and zoom notify through
/// [calendar], and the entries and the zone through [store]. It serves one
/// mounted workspace at a time, the last one given it.
///
/// The host makes it and disposes it in the `dispose` of the `State` that
/// made it. The routes the workspace opens lie above the route that shows
/// it, the forms' and the settings sheet's on the nearest [Navigator] and
/// the delete confirmation on the root one, and [NavigatorState.pop] pops
/// the top route first, so they close before a pop reaches the host's
/// route. Where the host removes the workspace while one of them is open
/// and disposes this controller, the settings sheet's changes of the
/// settings and the zone and the delete confirmation's Delete do nothing,
/// and a form writes to the store it was given, which, where
/// [CalendarWorkspaceController.caching] or
/// [CalendarWorkspaceController.zoned] made it, refuses each write as a
/// disposed store does.
final class CalendarWorkspaceController<T> extends ChangeNotifier {
  /// A controller of [store], which it shows and never disposes, setting
  /// its hours to [settings]' ([CalendarSettings.hours]), so a host that
  /// gives hours other than the store's and has a listener on [store]
  /// already makes it outside a build, as [CalendarStore.hours] asks.
  ///
  /// It calls [editPolicyOf] with [settings] first, so its throw goes on
  /// and leaves nothing made or set, then makes the [calendar] of [view]
  /// and [selectedDay], each null for the calendar's own choice when it
  /// binds it, and [zones]: holding the store's zone where the store
  /// refuses the device's zone ([CalendarStore.allowsDeviceZone]) and holds
  /// a zone, so the settings sheet marks it, and empty otherwise.
  CalendarWorkspaceController({
    required CalendarStore<T> store,
    CalendarSettings settings = const CalendarSettings(),
    CalendarEditPolicy<T> Function(CalendarSettings settings)? editPolicyOf,
    CalendarViewKind? view,
    DateTime? selectedDay,
  }) : this._(
         _policyOf(editPolicyOf, settings),
         store,
         ownsStore: false,
         settings: settings,
         editPolicyOf: editPolicyOf,
         view: view,
         selectedDay: selectedDay,
       );

  /// A controller of a [CachingCalendarStore] it makes and disposes, over
  /// [dataSource], applying the changes [changes] announces, on [zone]'s
  /// clock, null for the device's, in [settings]' hours, reading [readAhead]
  /// days on each side of the range it shows, 2 unless given, which keeps
  /// the shown days read across a change of zone in the settings sheet
  /// ([CachingCalendarStore.readAhead]).
  ///
  /// It calls [editPolicyOf] first, as the store's constructor does, then
  /// makes the store, letting its [ArgumentError] for a negative
  /// [readAhead], and its [ArgumentError] naming `dataSource` for a
  /// [dataSource] that is also a [CalendarZonedDataSource] or a
  /// [CalendarZonedAvailabilitySource], go on with nothing else made, then
  /// [calendar] and [zones].
  CalendarWorkspaceController.caching({
    required CalendarDataSource<T> dataSource,
    Stream<CalendarSourceChange<T>>? changes,
    Location? zone,
    int readAhead = 2,
    CalendarSettings settings = const CalendarSettings(),
    CalendarEditPolicy<T> Function(CalendarSettings settings)? editPolicyOf,
    CalendarViewKind? view,
    DateTime? selectedDay,
  }) : this._(
         _policyOf(editPolicyOf, settings),
         CachingCalendarStore<T>(
           dataSource: dataSource,
           changes: changes,
           hours: settings.hours,
           zone: zone,
           readAhead: readAhead,
         ),
         ownsStore: true,
         settings: settings,
         editPolicyOf: editPolicyOf,
         view: view,
         selectedDay: selectedDay,
       );

  /// A controller of a [CachingCalendarStore.zoned] it makes and disposes,
  /// over [dataSource], a source on the clock of a named zone, applying the
  /// changes [changes] announces, on [zone]'s clock, in [settings]' hours,
  /// reading [readAhead] days on each side of the range it shows, 2 unless
  /// given, as [CalendarWorkspaceController.caching] does. The store
  /// refuses the device's zone, so the settings sheet offers none, and
  /// [zones] holds [zone], whose chip the sheet marks.
  ///
  /// It calls [editPolicyOf] first, then makes the store, letting its
  /// [ArgumentError] for a negative [readAhead], and its [ArgumentError]
  /// naming `dataSource` for a [dataSource] that is also a
  /// [CalendarDataSource] or a [CalendarAvailabilitySource], go on with
  /// nothing else made, then [calendar] and [zones].
  CalendarWorkspaceController.zoned({
    required CalendarZonedDataSource<T> dataSource,
    required Location zone,
    Stream<CalendarSourceChange<T>>? changes,
    int readAhead = 2,
    CalendarSettings settings = const CalendarSettings(),
    CalendarEditPolicy<T> Function(CalendarSettings settings)? editPolicyOf,
    CalendarViewKind? view,
    DateTime? selectedDay,
  }) : this._(
         _policyOf(editPolicyOf, settings),
         CachingCalendarStore<T>.zoned(
           dataSource: dataSource,
           zone: zone,
           changes: changes,
           hours: settings.hours,
           readAhead: readAhead,
         ),
         ownsStore: true,
         settings: settings,
         editPolicyOf: editPolicyOf,
         view: view,
         selectedDay: selectedDay,
       );

  CalendarWorkspaceController._(
    this._policy,
    this._store, {
    required bool ownsStore,
    required CalendarSettings settings,
    required CalendarEditPolicy<T> Function(CalendarSettings settings)?
    editPolicyOf,
    required CalendarViewKind? view,
    required DateTime? selectedDay,
  }) : _ownsStore = ownsStore,
       _settings = settings,
       _editPolicyOf = editPolicyOf,
       _calendar = CalendarController(view: view, selectedDay: selectedDay),
       _zones = CalendarZoneController(zones: _zonesOf(_store)) {
    _store.hours = settings.hours;
  }

  /// The zones a controller of [store] starts with: the store's zone where
  /// the store refuses the device's zone and holds one, so a chip marks the
  /// zone the calendar reads, and none otherwise.
  static List<Location> _zonesOf(CalendarStore<Object?> store) {
    final zone = store.zone;
    if (store.allowsDeviceZone || zone == null) {
      return const <Location>[];
    }
    return <Location>[zone];
  }

  /// The policy [editPolicyOf] gives [settings], or with no [editPolicyOf]
  /// [CalendarSettings.editPolicyFor].
  static CalendarEditPolicy<T> _policyOf<T>(
    CalendarEditPolicy<T> Function(CalendarSettings settings)? editPolicyOf,
    CalendarSettings settings,
  ) {
    if (editPolicyOf == null) {
      return settings.editPolicyFor<T>();
    }
    return editPolicyOf(settings);
  }

  final CalendarStore<T> _store;
  final bool _ownsStore;
  final CalendarController _calendar;
  final CalendarZoneController _zones;
  CalendarSettings _settings;
  final CalendarEditPolicy<T> Function(CalendarSettings settings)?
  _editPolicyOf;
  CalendarEditPolicy<T> _policy;

  /// The state of the workspace showing this controller, or null.
  _CalendarWorkspaceState<T>? _workspace;

  /// The store of the workspace's entries, which its calendar shows and its
  /// forms write to, and whose zone its settings sheet sets.
  CalendarStore<T> get store {
    return _store;
  }

  /// The calendar's controller: its view, selected day, visible range and
  /// zoom sizes, which notify through it.
  CalendarController get calendar {
    return _calendar;
  }

  /// The zones the user added in the settings sheet's manage mode, which
  /// the sheet's chips offer, the store's zone among them from the start
  /// where the store refuses the device's zone.
  CalendarZoneController get zones {
    return _zones;
  }

  /// The settings the workspace's calendar, forms and settings sheet show.
  ///
  /// Set to settings not `==` to these, it calls the `editPolicyOf` it was
  /// made with on them, then holds them and that policy, sets [store]'s
  /// hours to theirs and notifies its listeners once; set to `==` settings
  /// it does nothing. A throw of `editPolicyOf` goes on to the caller and
  /// leaves the settings, [editPolicy] and the store's hours as they were,
  /// notifying nothing. Like the store's hours, it is not set during a
  /// build; and hours off the grid of the settings' slots make the
  /// calendar's build throw, as `CalendarView` documents.
  CalendarSettings get settings {
    return _settings;
  }

  set settings(CalendarSettings value) {
    if (value == _settings) {
      return;
    }
    final policy = _policyOf(_editPolicyOf, value);
    _settings = value;
    _policy = policy;
    _store.hours = value.hours;
    notifyListeners();
  }

  /// The edit policy of [settings], which the calendar and the forms ask:
  /// what the `editPolicyOf` the controller was made with gave them, or with
  /// none [CalendarSettings.editPolicyFor]. It is made once per settings
  /// value, at construction and at each change of [settings], so it is one
  /// object while the settings stay, and a build cancels no gesture.
  CalendarEditPolicy<T> get editPolicy {
    return _policy;
  }

  /// Asks a create on the [calendar]'s selected day, as an app's add button
  /// does: where a workspace shows this controller,
  /// [CalendarController.createOn] of [CalendarController.selectedDay], with
  /// a rect of [Rect.zero], whose future it returns; otherwise it does
  /// nothing and returns null. The workspace opens the create form on the
  /// step the calendar reports, or on the day's all-day range where its
  /// [CalendarWorkspace.dayCreatesAllDay]; where the calendar reports the
  /// create refused, it says why, as a problem the rules answered or that
  /// no new entry can start on the day; and it says where the day's
  /// entries could not be read. Not called during a build.
  Future<void>? createOnSelectedDay() {
    if (_workspace == null) {
      return null;
    }
    return _calendar.createOn(_calendar.selectedDay, globalRect: Rect.zero);
  }

  /// Takes [state] as the workspace showing this controller, in place of
  /// any other.
  void _bind(_CalendarWorkspaceState<T> state) {
    _workspace = state;
  }

  /// Lets go of [state], where it is the workspace showing this controller.
  void _unbind(_CalendarWorkspaceState<T> state) {
    if (identical(_workspace, state)) {
      _workspace = null;
    }
  }

  /// Disposes [calendar], the store [CalendarWorkspaceController.caching]
  /// or [CalendarWorkspaceController.zoned] made, and [zones], in that
  /// order.
  @override
  void dispose() {
    _calendar.dispose();
    if (_ownsStore) {
      _store.dispose();
    }
    _zones.dispose();
    super.dispose();
  }
}

/// The body of an app's calendar screen: exactly one `CalendarView<T>`,
/// editable, over [controller]'s store and calendar, in its settings, with
/// the kit's settings sheet, entry forms and delete confirmation, and
/// messages in snack bars. It builds no [Scaffold] or app bar: an app puts
/// it in its own, with its own add button calling
/// [CalendarWorkspaceController.createOnSelectedDay].
///
/// It needs above it a [Navigator], a [ScaffoldMessenger] above that
/// [Navigator] with no other [ScaffoldMessenger] between that [Navigator]
/// and the workspace, and a [Scaffold] under that messenger, as an app's
/// [MaterialApp] and the [Scaffold] it puts the workspace in give: the
/// workspace shows its messages on the messenger above it, and a form's
/// Delete on the messenger above the [Navigator] the form opens on, which
/// must be the same one, and with no [Scaffold] under it
/// [ScaffoldMessengerState.showSnackBar] fails its assertion. An app that
/// shows snack bars of its own on that messenger gives them the motion the
/// workspace's run, since a style of another duration replaces the
/// messenger's animation controller and strands the snack bar being
/// hidden: [AnimationStyle.noAnimation] where
/// [MediaQuery.disableAnimationsOf] is true, else the
/// [CalendarKitThemeData.surfaceMotion] of [formTheme], or where that is
/// null of [CalendarKitTheme.of] at the workspace, and no style where that
/// motion's duration is null.
///
/// The calendar's header is the built-in one ([defaultCalendarHeaderBuilder])
/// and, 4 logical pixels after it at the row's end, a settings button drawn
/// as the header's view button, its tooltip
/// [CalendarKitLocalizations.settingsTooltip], which opens the kit's
/// [CalendarSettingsSheet] over a barrier of [settingsBarrierColor], with
/// its overlap section only where [settingsOffersOverlapSection]. The
/// sheet shows the controller's settings and the store's zone, following
/// them while it is open, and each change it reports sets the controller's
/// settings or the store's zone, where the workspace is mounted and still
/// shows the controller the sheet was opened for.
///
/// Where [onEntryTap] is null, a tap on an entry the calendar reports
/// editable opens the kit's edit form, and on any other the read-only
/// form; with one, a tap reports to it and opens no form. A create the
/// calendar's gestures or [CalendarWorkspaceController.createOnSelectedDay]
/// pick opens the create form on a draft of [draftPayloadOf]'s payload and
/// [draftColor], booked on the create's [CalendarCreateDetails.resources],
/// which are [createResources], or where [draftKindsOf] gives kinds for the
/// create's range, opens the sheet on a picker of them, whose pick opens
/// the form on a draft of the picked kind's payload and colour
/// ([showCalendarEntryCreateForm]); an Agenda card's Edit opens the edit form,
/// and its Delete asks first ([showCalendarEntryDeleteConfirmation]), then
/// deletes, or, for an occurrence, asks which occurrences it reaches
/// ([showCalendarEditScopeChoice]) and deletes those. Each form takes the
/// store, [delegate], [entryStyleOf], [offersRepeat], [seriesHorizonDays],
/// the forms' theme, the settings' hour labels, and where it takes them the
/// controller's edit policy, the settings' step and first weekday, and the
/// time now on the store's zone's clock, read from [clock], its day
/// [today] where given.
///
/// A move or a resize writes [CalendarStore.requestMove], or for an occurrence
/// asks which occurrences it reaches and writes
/// [CalendarStore.updateOccurrences], and once it is written hands a request
/// with warnings to [onMoveWarnings]; where it, or a card's delete, fails, a
/// snack bar says why in [delegate]'s words
/// ([CalendarEntryFormDelegate.moveFailureMessageOf] or
/// [CalendarEntryFormDelegate.deleteFailureMessageOf]), else in the kit's words
/// for a store's refusal, else that the entry was not saved or not deleted;
/// where that member throws, the snack bar shows the last and the throw goes on
/// to the zone the gesture ran in. A create on a day with no time left says
/// [CalendarKitLocalizations.createRefusedMessage], and one on a day whose read
/// failed [CalendarKitLocalizations.createReadFailedMessage]. A failure that
/// arrives after the workspace left the tree shows nothing.
///
/// A scoped write keeps an occurrence's id where it keeps its series and
/// date, and gives each occurrence it moves to another series or date the
/// id of that series and date: the calendar then shows the occurrence
/// under its new id, the block or card of its old id leaving and the new
/// one entering on the calendar theme's motion, at once where that motion
/// has no duration, and none left pending where the gesture dropped it.
///
/// The kit theme ([CalendarKitTheme.of]) and the kit strings
/// ([CalendarKitLocalizations.of]) are read as the workspace's dependencies
/// change; the delete confirmation and the scope choice run the kit theme's
/// dialog motion and the settings sheet's route its surface motion. The forms
/// draw in [formTheme], or the kit theme where it is null, and every snack bar
/// the workspace shows runs that theme's surface motion, after the platform's
/// animation setting, the motion a form's own Delete runs.
///
/// The workspace builds again only at a notify of [controller] or a build
/// of its parent: a zoom, a scroll, a selection or a store notify builds
/// only inside the calendar, and a build that changes no setting hands the
/// calendar `==` callbacks and header builder, the same edit policy, and
/// the [createResources] and [slotSearch] it was given.
class CalendarWorkspace<T> extends StatefulWidget {
  /// A workspace showing [controller].
  const CalendarWorkspace({
    super.key,
    required this.controller,
    required this.delegate,
    required this.draftPayloadOf,
    required this.draftColor,
    this.draftKindsOf,
    this.entryStyleOf,
    this.formTheme,
    this.blockBuilder,
    this.chipBuilder,
    this.cardBuilder,
    this.cardExtentOf,
    this.agendaHeaderBuilder,
    this.agendaHeaderExtentOf,
    this.agendaHeaderGap = 0.0,
    this.layoutBuilder,
    this.loadingBuilder,
    this.failureBuilder,
    this.entryKindOf,
    this.clock,
    this.today,
    this.bottomPadding = 0.0,
    this.settingsBarrierColor,
    this.settingsOffersOverlapSection = true,
    this.onEntryTap,
    this.createResources = const <CalendarResource>{},
    this.dayCreatesAllDay = false,
    this.slotSearch,
    this.onMoveWarnings,
    this.offersRepeat = false,
    this.seriesHorizonDays = CalendarSeriesRules.defaultHorizonDays,
  }) : assert(seriesHorizonDays >= 1);

  /// The state the workspace shows: its store, calendar controller, zones
  /// and settings. Another controller given in a later build takes the
  /// workspace's place on it.
  final CalendarWorkspaceController<T> controller;

  /// What makes the forms' fields and words a failed write.
  final CalendarEntryFormDelegate<T> delegate;

  /// The payload of a new entry's draft over the range a create picked,
  /// called once per create.
  final T Function(CalendarCreateRange range) draftPayloadOf;

  /// The colour of a new entry's draft.
  final Color draftColor;

  /// The kinds a create over a range may start as, called once per create:
  /// where it gives some, the create's sheet opens on a picker of them, and
  /// the form opens on a draft of the picked kind's payload and colour in
  /// place of [draftPayloadOf]'s and [draftColor]. Null, or an empty list,
  /// opens the form at once.
  final List<CalendarEntryKind<T>> Function(CalendarCreateRange range)?
  draftKindsOf;

  /// The style of each card of the forms' overlap notice; null for the
  /// notice's own. The calendar's blocks, chips and cards take their style
  /// only from [blockBuilder], [chipBuilder] and [cardBuilder], so an app
  /// whose builders are a `CalendarKitEntryBuilders` gives its
  /// `CalendarKitEntryBuilders.styleOf` here too, and the notice's cards
  /// match the calendar's.
  final CalendarKitEntryStyleOf<T>? entryStyleOf;

  /// The kit theme the forms draw in, and whose surface motion the
  /// workspace's snack bars run; null for the kit theme above the
  /// workspace.
  final CalendarKitThemeData? formTheme;

  /// The calendar's [CalendarView.blockBuilder]; null for the view's own.
  final CalendarBlockBuilder<T>? blockBuilder;

  /// The calendar's [CalendarView.chipBuilder]; null for the view's own.
  final CalendarChipBuilder<T>? chipBuilder;

  /// The calendar's [CalendarView.cardBuilder]; null for the view's own.
  final CalendarCardBuilder<T>? cardBuilder;

  /// The calendar's [CalendarView.cardExtentOf]; null for the view's own.
  final double Function(CalendarShownEntry<T> entry)? cardExtentOf;

  /// The calendar's [CalendarView.agendaHeaderBuilder]; null for the
  /// view's own.
  final CalendarAgendaHeaderBuilder? agendaHeaderBuilder;

  /// The calendar's [CalendarView.agendaHeaderExtentOf]; null for the
  /// view's own.
  final double Function(CalendarAgendaHeaderDetails details)?
  agendaHeaderExtentOf;

  /// The calendar's [CalendarView.agendaHeaderGap], in logical pixels.
  final double agendaHeaderGap;

  /// The calendar's [CalendarView.layoutBuilder]; null for the view's own.
  final CalendarLayoutBuilder? layoutBuilder;

  /// The calendar's [CalendarView.loadingBuilder]; null for the view's own.
  final CalendarLoadingBuilder? loadingBuilder;

  /// The calendar's [CalendarView.failureBuilder]; null for the view's own.
  final CalendarFailureBuilder? failureBuilder;

  /// The calendar's [CalendarView.entryKindOf]; null leaves it out.
  final String? Function(CalendarEntry<T> entry)? entryKindOf;

  /// Reads the current time: the calendar's [CalendarView.clock], the
  /// time the forms' policy is asked at, on the store's zone's clock, and
  /// the settings sheet's clock. Null reads [DateTime.now].
  final DateTime Function()? clock;

  /// The day the calendar marks as today ([CalendarView.today]), and the
  /// forms' today; null for the day [clock] reads.
  final DateTime? today;

  /// The room the calendar keeps at its bottom, in logical pixels, for
  /// what the app lays over it, such as its add button
  /// ([CalendarView.bottomPadding]).
  final double bottomPadding;

  /// The colour of the settings sheet's barrier; null for the Material
  /// theme's `BottomSheetThemeData.modalBarrierColor`.
  final Color? settingsBarrierColor;

  /// Whether the settings sheet shows its overlap section
  /// ([CalendarSettingsSheet.offersOverlapSection]), true unless given:
  /// false for an app whose edit policy fixes whether entries may overlap.
  /// Read as the sheet opens.
  final bool settingsOffersOverlapSection;

  /// Called with each tap on an entry that the calendar reports
  /// ([CalendarView.onEntryTap]), in place of the form a tap opens, as for
  /// an app that shows its entries on screens of its own; null opens the
  /// kit's forms. The callback called is the one the workspace holds when
  /// the tap comes.
  final ValueChanged<CalendarEntryTapDetails<T>>? onEntryTap;

  /// The resources each create the calendar reports books
  /// ([CalendarView.createResources]): the calendar tests a create's slot
  /// as booking them, and the create form opens on a draft booked on them.
  /// Read as given, so an app replaces the set rather than changing it.
  final Set<CalendarResource> createResources;

  /// Whether a create on a whole day, Month's long press and
  /// [CalendarWorkspaceController.createOnSelectedDay], opens the create
  /// form on an all-day draft over the day rather than on a step
  /// ([CalendarView.dayCreatesAllDay]); false by default.
  final bool dayCreatesAllDay;

  /// The calendar's [CalendarView.slotSearch], which its
  /// [CalendarController.searchSlots] asks, such as an app's own asking a
  /// server; null for the calendar's default search over the store.
  final CalendarSlotSearch? slotSearch;

  /// Whether the create form over a store that allows series shows the
  /// repeat field, and whether an occurrence's form may change its repeat
  /// ([CalendarEntryForm.offersRepeat]). False by default.
  final bool offersRepeat;

  /// The days the series writes are checked over, at least 1
  /// ([CalendarEntryForm.seriesHorizonDays]).
  final int seriesHorizonDays;

  /// Called with each grid move or resize request whose
  /// [CalendarMoveRequest.warnings] are not empty, once the store has
  /// written it ([CalendarStore.requestMove], or for an occurrence
  /// [CalendarStore.updateOccurrences]), where the workspace is still
  /// mounted and shows the controller the request came through; never for
  /// a write that fails. The callback called is the one the workspace held
  /// when the request came. Null hands the warnings to no one.
  final ValueChanged<CalendarMoveRequest<T>>? onMoveWarnings;

  @override
  State<CalendarWorkspace<T>> createState() {
    return _CalendarWorkspaceState<T>();
  }
}

class _CalendarWorkspaceState<T> extends State<CalendarWorkspace<T>> {
  /// The style of the header's settings button, as the built-in header's
  /// view button: a 32 px circle around a 22 px icon.
  static const ButtonStyle _headerButton = ButtonStyle(
    visualDensity: VisualDensity.compact,
    fixedSize: WidgetStatePropertyAll<Size>(Size.square(32.0)),
    padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(EdgeInsets.zero),
    iconSize: WidgetStatePropertyAll<double>(22.0),
    shape: WidgetStatePropertyAll<OutlinedBorder>(CircleBorder()),
  );

  late CalendarKitLocalizations _strings;

  /// The kit theme above, before the platform's animation setting, and
  /// with it, read in [didChangeDependencies].
  late CalendarKitThemeData _kitThemeData;
  late CalendarKitThemeData _kitTheme;

  /// The calendar's and Material's strings, which word a refused series
  /// write, resolved in [didChangeDependencies].
  late CalendarLocalizations _calendarStrings;
  late MaterialLocalizations _materialStrings;

  /// The forms' theme, which the openers install above each form, and the
  /// same after the platform's animation setting, which the snack bars
  /// run, resolved in [build]. A form applies that setting itself as it
  /// changes, so the openers take the theme before it.
  late CalendarKitThemeData _formTheme;
  late CalendarKitThemeData _messageTheme;

  @override
  void initState() {
    super.initState();
    widget.controller._bind(this);
    widget.controller.addListener(_settingsChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _strings = CalendarKitLocalizations.of(context);
    _calendarStrings = CalendarLocalizations.of(context);
    _materialStrings = MaterialLocalizations.of(context);
    final kit = calendarKitThemeBeforePlatform(context);
    _kitThemeData = kit;
    _kitTheme = calendarKitThemeOnPlatform(context, kit);
  }

  @override
  void didUpdateWidget(CalendarWorkspace<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.controller;
    if (!identical(old, widget.controller)) {
      old.removeListener(_settingsChanged);
      old._unbind(this);
      widget.controller._bind(this);
      widget.controller.addListener(_settingsChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_settingsChanged);
    widget.controller._unbind(this);
    super.dispose();
  }

  void _settingsChanged() {
    setState(() {});
  }

  /// Whether the workspace is mounted and still shows [controller].
  bool _shows(CalendarWorkspaceController<T> controller) {
    return mounted && identical(widget.controller, controller);
  }

  /// The time the forms' policy is asked at when called: the clock's
  /// reading on the clock of the store's zone, the device's with none,
  /// with the workspace's today, or else that reading, as its today.
  CalendarNow _now() {
    final time = CalendarDates.inZone(
      (widget.clock ?? DateTime.now)(),
      zone: widget.controller.store.zone,
    );
    return CalendarNow(time: time, today: widget.today ?? time);
  }

  /// Reports the tap to [CalendarWorkspace.onEntryTap] where it is given,
  /// and otherwise opens the form of the tapped entry: editable where the
  /// calendar reports it so, and read-only otherwise.
  void _openEntry(CalendarEntryTapDetails<T> details) {
    final onEntryTap = widget.onEntryTap;
    if (onEntryTap != null) {
      onEntryTap(details);
      return;
    }
    final id = details.entry.id!;
    if (details.editable) {
      _openEditFormOf(id);
      return;
    }
    final controller = widget.controller;
    showCalendarEntryDetails<T>(
      context,
      store: controller.store,
      id: id,
      delegate: widget.delegate,
      hourLabelFormat: controller.settings.hourLabelFormat,
      now: _now,
      entryStyleOf: widget.entryStyleOf,
      theme: _formTheme,
    );
  }

  void _openEditForm(CalendarEntry<T> entry) {
    _openEditFormOf(entry.id!);
  }

  void _openEditFormOf(String id) {
    final controller = widget.controller;
    final settings = controller.settings;
    showCalendarEntryEditForm<T>(
      context,
      store: controller.store,
      id: id,
      delegate: widget.delegate,
      hourLabelFormat: settings.hourLabelFormat,
      policy: controller.editPolicy,
      now: _now,
      minuteStep: settings.snapMinutes,
      firstColumn: settings.weekdays.firstColumn,
      entryStyleOf: widget.entryStyleOf,
      theme: _formTheme,
      offersRepeat: widget.offersRepeat,
      seriesHorizonDays: widget.seriesHorizonDays,
    );
  }

  Future<void> _create(CalendarCreateDetails details) {
    final controller = widget.controller;
    final settings = controller.settings;
    return showCalendarEntryCreateForm<T>(
      context,
      store: controller.store,
      range: details.range,
      payload: widget.draftPayloadOf(details.range),
      color: widget.draftColor,
      delegate: widget.delegate,
      hourLabelFormat: settings.hourLabelFormat,
      policy: controller.editPolicy,
      now: _now,
      minuteStep: settings.snapMinutes,
      firstColumn: settings.weekdays.firstColumn,
      entryStyleOf: widget.entryStyleOf,
      theme: _formTheme,
      resources: details.resources,
      kinds:
          widget.draftKindsOf?.call(details.range) ??
          const <CalendarEntryKind<Never>>[],
      offersRepeat: widget.offersRepeat,
      seriesHorizonDays: widget.seriesHorizonDays,
    );
  }

  /// The rules a series write or an options ask through [controller] is
  /// checked under now, over [horizonDays] days: its edit policy, its
  /// store's hours and its settings' step. A write passes
  /// [CalendarWorkspace.seriesHorizonDays]; an ask, which reads no horizon,
  /// passes [CalendarSeriesRules.defaultHorizonDays], so no ask throws for
  /// a horizon under 1.
  CalendarSeriesRules<T> _seriesRulesOf(
    CalendarWorkspaceController<T> controller, {
    required int horizonDays,
  }) {
    return calendarKitSeriesRulesOf(
      controller.store,
      editRules: CalendarEditRules<T>(
        policy: controller.editPolicy,
        hours: controller.store.hours,
        slotMinutes: controller.settings.snapMinutes,
      ),
      now: _now(),
      horizonDays: horizonDays,
    );
  }

  /// What [controller]'s store takes now of an edit of an occurrence to
  /// [entry]'s times and fields (`CalendarStore.occurrenceEditOptions`),
  /// asked with no rule; null where it holds no live occurrence of
  /// [entry]'s id.
  CalendarOccurrenceEditOptions? _editOptionsOf(
    CalendarWorkspaceController<T> controller,
    CalendarEntry<T> entry,
  ) {
    return controller.store.occurrenceEditOptions(
      CalendarOccurrenceEdit<T>(entry: entry, scope: CalendarEditScope.all),
      _seriesRulesOf(
        controller,
        horizonDays: CalendarSeriesRules.defaultHorizonDays,
      ),
    );
  }

  /// Shows [error]'s failure in [wordingOf]'s words, else the kit's, else
  /// [fallback], where the workspace is mounted.
  void _writeFailed(
    Object error,
    String? Function(Object error) wordingOf,
    String fallback,
  ) {
    if (mounted) {
      showCalendarKitWriteFailure(
        ScaffoldMessenger.of(context),
        error: error,
        wordingOf: wordingOf,
        strings: _strings,
        fallback: fallback,
        theme: _messageTheme,
        calendarStrings: _calendarStrings,
        materialStrings: _materialStrings,
      );
    }
  }

  /// Writes a grid move or resize, and says why where it fails; once it is
  /// written, hands a request with warnings to the
  /// [CalendarWorkspace.onMoveWarnings] read before the write, where the
  /// workspace still shows the controller the request came through. For an
  /// occurrence it first asks which occurrences the move reaches, among
  /// the scopes the store's options query answers for the requested entry
  /// ([_editOptionsOf]), This item alone where it answers null, and writes
  /// the occurrence the store then shows with the request's times and kind
  /// through [calendarKitWriteOccurrence]; it writes nothing where the
  /// choice is cancelled or the workspace no longer shows the controller,
  /// and says the entry was not saved where the store answers no scope,
  /// or, asked again once a scope is picked, the store then shows the
  /// occurrence no longer, answers null or no longer answers the picked
  /// scope.
  Future<void> _move(CalendarMoveRequest<T> request) async {
    final controller = widget.controller;
    final delegate = widget.delegate;
    final onMoveWarnings = widget.onMoveWarnings;
    final store = controller.store;
    final key = request.entry.occurrenceKey;
    try {
      if (key == null) {
        await store.requestMove(request.requested);
      } else {
        final scopes =
            _editOptionsOf(controller, request.requested)?.scopes ??
            const <CalendarEditScope>{CalendarEditScope.thisOccurrence};
        if (scopes.isEmpty) {
          _showMessage(_strings.saveFailedMessage);
          return;
        }
        final scope = await showCalendarKitEditScopeChoice(
          context,
          motion: _kitTheme.dialogMotion,
          scopes: scopes,
        );
        if (scope == null || !_shows(controller)) {
          return;
        }
        final shown = store.storedEntry(request.entry.id!);
        if (shown == null) {
          _showMessage(_strings.saveFailedMessage);
          return;
        }
        final requested = request.requested;
        final edited = shown.copyWith(
          start: requested.start,
          end: requested.end,
          isAllDay: requested.isAllDay,
        );
        final options = _editOptionsOf(controller, edited);
        if (options == null || !options.scopes.contains(scope)) {
          _showMessage(_strings.saveFailedMessage);
          return;
        }
        await calendarKitWriteOccurrence(
          store,
          shown: shown,
          edited: edited,
          scope: scope,
          rules: _seriesRulesOf(
            controller,
            horizonDays: widget.seriesHorizonDays,
          ),
        );
      }
    } on Object catch (error) {
      _writeFailed(
        error,
        delegate.moveFailureMessageOf,
        _strings.saveFailedMessage,
      );
      return;
    }
    if (onMoveWarnings != null &&
        request.warnings.isNotEmpty &&
        _shows(controller)) {
      onMoveWarnings(request);
    }
  }

  /// Asks first, then deletes [entry] from the store of the controller the
  /// request came through, where Delete was pressed and the workspace still
  /// shows that controller, and says why where the delete fails. For an
  /// occurrence it asks which occurrences the delete reaches in place of
  /// the confirmation, among the scopes the store's options query
  /// (`CalendarStore.occurrenceDeleteOptions`) answers, This item alone
  /// where it answers null, deletes those through
  /// [calendarKitDeleteOccurrence], and deletes nothing, saying so, where
  /// the store answers no scope, or then holds the series or the
  /// occurrence no longer.
  Future<void> _confirmDelete(CalendarEntry<T> entry) async {
    final controller = widget.controller;
    final delegate = widget.delegate;
    final store = controller.store;
    final id = entry.id!;
    final key = entry.occurrenceKey;
    CalendarEditScope? scope;
    if (key == null) {
      final confirmed = await showCalendarEntryDeleteConfirmation(
        context,
        theme: _kitTheme,
      );
      if (!confirmed || !_shows(controller)) {
        return;
      }
    } else {
      final scopes =
          store
              .occurrenceDeleteOptions(
                CalendarOccurrenceDelete(id: id, scope: CalendarEditScope.all),
                _seriesRulesOf(
                  controller,
                  horizonDays: CalendarSeriesRules.defaultHorizonDays,
                ),
              )
              ?.scopes ??
          const <CalendarEditScope>{CalendarEditScope.thisOccurrence};
      if (scopes.isEmpty) {
        _showMessage(_strings.deleteFailedMessage);
        return;
      }
      scope = await showCalendarKitEditScopeChoice(
        context,
        motion: _kitTheme.dialogMotion,
        scopes: scopes,
        deletes: true,
      );
      if (scope == null || !_shows(controller)) {
        return;
      }
      if (store.storedSeries(key.seriesId) == null ||
          store.storedEntry(id) == null) {
        _showMessage(_strings.deleteFailedMessage);
        return;
      }
    }
    try {
      if (scope == null) {
        await store.requestDelete(id);
      } else {
        await calendarKitDeleteOccurrence(
          store,
          id: id,
          scope: scope,
          rules: _seriesRulesOf(
            controller,
            horizonDays: widget.seriesHorizonDays,
          ),
        );
      }
    } on Object catch (error) {
      _writeFailed(
        error,
        delegate.deleteFailureMessageOf,
        _strings.deleteFailedMessage,
      );
    }
  }

  /// Shows why the calendar refused a create, worded as the entry form
  /// words a schedule's problems ([CalendarEntryForm.scheduleProblemMessage]):
  /// the first problem the rules answered for its range other than a
  /// refused overlap, which the form's overlap notice states, else that
  /// overlap; and [CalendarKitLocalizations.createRefusedMessage] where they
  /// answered none, as for a day whose hours leave no slot.
  void _createRefused(CalendarCreateRefusal refusal) {
    final problems = refusal.problems;
    if (problems.isEmpty) {
      _showMessage(_strings.createRefusedMessage);
      return;
    }
    final problem = problems.firstWhere(
      (problem) {
        return problem is! CalendarScheduleOverlapRefused;
      },
      orElse: () {
        return problems.first;
      },
    );
    _showMessage(
      CalendarEntryForm.scheduleProblemMessage(
        problem,
        strings: _strings,
        calendarStrings: _calendarStrings,
        dayLimit: widget.controller.editPolicy.dayLimit,
      ),
    );
  }

  void _createReadFailed(DateTime day) {
    _showMessage(_strings.createReadFailedMessage);
  }

  void _showMessage(String message) {
    showCalendarKitSnackBar(
      ScaffoldMessenger.of(context),
      message,
      _messageTheme,
    );
  }

  /// Opens the settings sheet for the controller shown now, following its
  /// settings and its store's zone; a change the sheet reports applies
  /// only while the workspace is mounted and still shows that controller.
  void _openSettings() {
    final controller = widget.controller;
    final clock = widget.clock ?? DateTime.now;
    showCalendarKitSettingsRoute(
      context,
      theme: _kitTheme,
      barrierColor: widget.settingsBarrierColor,
      builder: (context) {
        return _WorkspaceSettingsSheet<T>(
          controller: controller,
          clock: clock,
          offersOverlapSection: widget.settingsOffersOverlapSection,
          onChanged: (settings) {
            if (_shows(controller)) {
              controller.settings = settings;
            }
          },
          onZoneChanged: (zone) {
            if (_shows(controller)) {
              controller.store.zone = zone;
            }
          },
        );
      },
    );
  }

  /// The calendar's built-in header, then 4 px on, at the row's end, the
  /// settings button, drawn as the header's view button is.
  Widget _buildHeader(BuildContext context, CalendarHeaderDetails details) {
    return Row(
      children: <Widget>[
        Expanded(child: defaultCalendarHeaderBuilder(context, details)),
        const SizedBox(width: 4.0),
        IconButton(
          icon: const Icon(Icons.tune),
          tooltip: _strings.settingsTooltip,
          color: CalendarTheme.of(context).text,
          style: _headerButton,
          onPressed: _openSettings,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final formTheme = widget.formTheme;
    _formTheme = formTheme ?? _kitThemeData;
    _messageTheme = formTheme == null
        ? _kitTheme
        : calendarKitThemeOnPlatform(context, formTheme);
    final controller = widget.controller;
    final settings = controller.settings;
    return CalendarView<T>(
      store: controller.store,
      controller: controller.calendar,
      editable: true,
      editPolicy: controller.editPolicy,
      weekdays: settings.weekdays,
      slotMinutes: settings.slotMinutes,
      snapMinutes: settings.snapMinutes,
      hourLabelFormat: settings.hourLabelFormat,
      monthLayout: settings.monthLayout,
      clock: widget.clock,
      today: widget.today,
      blockBuilder: widget.blockBuilder,
      chipBuilder: widget.chipBuilder,
      cardBuilder: widget.cardBuilder,
      cardExtentOf: widget.cardExtentOf,
      agendaHeaderBuilder: widget.agendaHeaderBuilder,
      agendaHeaderExtentOf: widget.agendaHeaderExtentOf,
      agendaHeaderGap: widget.agendaHeaderGap,
      layoutBuilder: widget.layoutBuilder,
      loadingBuilder: widget.loadingBuilder,
      failureBuilder: widget.failureBuilder,
      entryKindOf: widget.entryKindOf,
      onEntryTap: _openEntry,
      onCreateRange: _create,
      onMoveRequest: _move,
      onEditRequest: _openEditForm,
      onDeleteRequest: _confirmDelete,
      onCreateRefused: _createRefused,
      onCreateReadFailed: _createReadFailed,
      headerBuilder: _buildHeader,
      bottomPadding: widget.bottomPadding,
      createResources: widget.createResources,
      dayCreatesAllDay: widget.dayCreatesAllDay,
      slotSearch: widget.slotSearch,
    );
  }
}

/// The settings sheet of a workspace's settings route, which shows
/// [controller]'s settings and its store's zone and follows them while it
/// is open.
class _WorkspaceSettingsSheet<T> extends StatefulWidget {
  const _WorkspaceSettingsSheet({
    required this.controller,
    required this.clock,
    required this.offersOverlapSection,
    required this.onChanged,
    required this.onZoneChanged,
  });

  final CalendarWorkspaceController<T> controller;
  final DateTime Function() clock;
  final bool offersOverlapSection;
  final ValueChanged<CalendarSettings> onChanged;
  final ValueChanged<Location?> onZoneChanged;

  @override
  State<_WorkspaceSettingsSheet<T>> createState() {
    return _WorkspaceSettingsSheetState<T>();
  }
}

class _WorkspaceSettingsSheetState<T>
    extends State<_WorkspaceSettingsSheet<T>> {
  /// The settings and the zone the last build gave the sheet.
  late CalendarSettings _settings;
  late Location? _zone;

  @override
  void initState() {
    super.initState();
    final controller = widget.controller;
    _settings = controller.settings;
    _zone = controller.store.zone;
    controller.addListener(_follow);
    controller.store.addListener(_follow);
  }

  @override
  void dispose() {
    // A notifier disposed meanwhile allows a removal.
    widget.controller.removeListener(_follow);
    widget.controller.store.removeListener(_follow);
    super.dispose();
  }

  /// Builds the sheet again where the controller's settings or the store's
  /// zone differ from what the last build gave it, and does nothing
  /// otherwise; a zone is compared by name, as the sheet compares it.
  void _follow() {
    final controller = widget.controller;
    final settings = controller.settings;
    final zone = controller.store.zone;
    if (settings == _settings && zone?.name == _zone?.name) {
      return;
    }
    setState(() {
      _settings = settings;
      _zone = zone;
    });
  }

  /// Reports [settings], then, where the controller did not take them, as
  /// where a listener set them back, the policy threw or the workspace
  /// shows another controller, has the sheet show the controller's again.
  void _settingsChanged(CalendarSettings settings) {
    try {
      widget.onChanged(settings);
    } finally {
      if (widget.controller.settings != settings) {
        _showAgain(() {
          _settings = settings;
        });
      }
    }
  }

  /// Reports [zone], then, where the store did not take it, has the sheet
  /// show the store's zone again, as [_settingsChanged] does.
  void _zoneChanged(Location? zone) {
    try {
      widget.onZoneChanged(zone);
    } finally {
      if (widget.controller.store.zone?.name != zone?.name) {
        _showAgain(() {
          _zone = zone;
        });
      }
    }
  }

  /// Has the sheet show the controller's settings and the store's zone in
  /// place of a change it holds, which it reported and the controller did
  /// not take. The sheet takes a value only from a widget whose value
  /// differs from its last widget's, so this frame gives it the change it
  /// holds, which [holdChange] sets, and the frame after the controller's.
  void _showAgain(VoidCallback holdChange) {
    if (!mounted) {
      return;
    }
    setState(holdChange);
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      if (mounted) {
        _follow();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return CalendarSettingsSheet(
      settings: _settings,
      zone: _zone,
      zones: widget.controller.zones,
      clock: widget.clock,
      onChanged: _settingsChanged,
      onZoneChanged: _zoneChanged,
      offersDeviceZone: widget.controller.store.allowsDeviceZone,
      offersOverlapSection: widget.offersOverlapSection,
    );
  }
}
