/// A workspace calendar over a calendar API: the kit's [CalendarWorkspace],
/// in Agenda, Day, Week and Month, in the demo's [Scaffold], under its app
/// bar, with its add button.
///
/// The workspace reads the range it shows through the [CachingCalendarStore]
/// its [CalendarWorkspaceController] makes over a [CalendarApiSource], which
/// caches the days it has read and writes one change per item at a time,
/// over a [MockCalendarApi] seeded around today where no API is given. It
/// draws its items with [harborItemBuilders], unless given others, in the
/// Harbor theme, [harborCalendarTheme], with the kit's parts in
/// [harborKitTheme] and the item form in the theme [itemFormThemeOf] gives,
/// and a screen reader hears each of Month's chips name its item's type.
///
/// The calendar opens on Agenda and today, and is always editable. The add
/// button floats over the calendar's bottom right corner in every view, and
/// asks a create on the selected day
/// ([CalendarWorkspaceController.createOnSelectedDay]), in Agenda the day a
/// tap on the calendar card or a drag of the list selects. Week's, Day's
/// and Month's grids keep their last slot and their last week clear of it,
/// above the screen's bottom inset too, while Agenda's rows pass under it.
///
/// The settings the calendar opens on ([WorkspaceCalendarExample.settings])
/// hold the history lock and Month's layout, which the settings sheet does
/// not offer. The lock, off unless they turn it on, keeps the past as it
/// is: no item before today, or with [CalendarSettings.lockEarlierToday]
/// before now, is moved, resized, edited or deleted, nor does an item move,
/// resize or get created there, and an item in progress changes only its
/// end. A create with no time left after the lock on its day says so.
///
/// The settings sheet's overlap switch, on unless [settings] turn it off,
/// lets items overlap: Week's and Day's moves, resizes and creates then go
/// over other items' times, the items sharing a time side by side, and a
/// [MockCalendarApi] stores them. Off, the gestures keep to free time and
/// the mock API refuses an item whose new times share time with another.
///
/// The settings sheet's time zone part lists the zones of the loaded zone
/// database, which the calendar loads when it opens where its host has
/// loaded none. The store reads [WorkspaceCalendarExample.readAhead] days
/// on each side of the range it shows, so a change of zone finds the shown
/// days read.
///
/// A create, from the add button or a gesture, opens a sheet on the item
/// types ([itemKindsOf]) and, once one is tapped, grows it into the item
/// form for a new item of that type.
///
/// The rest is the workspace's: its header, with the Today button, the view
/// button and the settings button, its settings sheet, the item form a tap,
/// a create or Agenda's Edit opens, Agenda's Delete, which asks first, and
/// the messages that say why a create or a write failed, in the words of
/// the demo's form delegate ([itemFormDelegate]) where it gives some.
library;

import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest_all.dart' as tz_all;
import 'package:timezone/timezone.dart' as tz;
import 'package:widgets_extended/widgets_extended.dart';

import 'calendar_api.dart';
import 'calendar_api_source.dart';
import 'calendar_item.dart';
import 'calendar_settings.dart';
import 'harbor_theme.dart';
import 'item_builders.dart';
import 'item_form.dart';
import 'mock_calendar_api.dart';

/// The calendar under its own Harbor theme, whatever the host's theme.
class WorkspaceCalendarExample extends StatelessWidget {
  const WorkspaceCalendarExample({
    super.key,
    this.today,
    this.api,
    this.clock,
    this.settings = const CalendarSettings(),
    this.calendarTheme,
    this.builders = harborItemBuilders,
    this.readAhead = 2,
  });

  /// The day the calendar opens on and marks as today. Null opens on the
  /// day [clock] reads and marks the day it reads from then on, so the
  /// mark moves at midnight.
  final DateTime? today;

  /// The store the calendar reads and writes, read once when the calendar
  /// is first built. Null uses a [MockCalendarApi] seeded around [today],
  /// at [defaultCalendarLatency] and with no failures.
  final CalendarApi? api;

  /// Reads the current time, which the timed grids mark with a line. The
  /// calendar reads it when first built and again at the start of each
  /// minute. Null reads [DateTime.now].
  final DateTime Function()? clock;

  /// The settings the calendar opens on; the settings sheet then changes
  /// those it offers. The
  /// history lock and Month's layout, which it does not offer, keep the
  /// values these give.
  final CalendarSettings settings;

  /// The theme the calendar's views draw with; null gives
  /// [harborCalendarTheme]. It shadows any [CalendarTheme] of the host's.
  /// Where the platform asks for no animations
  /// ([MediaQuery.disableAnimationsOf]), the calendar draws with it at no
  /// motion ([CalendarThemeData.motionDuration] zero).
  final CalendarThemeData? calendarTheme;

  /// What the views draw their items and states with, [harborItemBuilders]
  /// unless given; a null field gives the view's default.
  final ItemBuilders builders;

  /// The days the store reads on each side of the range it shows
  /// ([CachingCalendarStore.readAhead]), 2 unless given, which keeps the
  /// shown days read across a change between any two zones once the
  /// store's reads have answered.
  final int readAhead;

  /// The room the calendar keeps under its grids for the add button
  /// ([CalendarView.bottomPadding]), past the screen's bottom inset, which
  /// the calendar keeps itself: the margin a
  /// [FloatingActionButtonLocation.endFloat] button keeps from the bottom
  /// of the safe area, a regular Material 3 button's 56 px height, and an
  /// 8 px gap above it.
  static const double addButtonRoom = kFloatingActionButtonMargin + 56.0 + 8.0;

  static final ThemeData _theme = buildHarborTheme();

  @override
  Widget build(BuildContext context) {
    // Above the screen's state, so every dialog, menu and sheet the
    // workspace opens from its own context captures the three themes.
    final theme = calendarTheme ?? harborCalendarTheme;
    final shown = HarborMotion.animates(context)
        ? theme
        : theme.copyWith(motionDuration: Duration.zero);
    return Theme(
      data: _theme,
      child: CalendarTheme(
        data: shown,
        child: CalendarKitTheme(
          data: harborKitTheme,
          child: _WorkspaceScreen(
            today: today,
            api: api,
            clock: clock ?? DateTime.now,
            settings: settings,
            builders: builders,
            readAhead: readAhead,
            formTheme: itemFormThemeOf(shown),
          ),
        ),
      ),
    );
  }
}

class _WorkspaceScreen extends StatefulWidget {
  const _WorkspaceScreen({
    required this.today,
    required this.api,
    required this.clock,
    required this.settings,
    required this.builders,
    required this.readAhead,
    required this.formTheme,
  });

  final DateTime? today;
  final CalendarApi? api;
  final DateTime Function() clock;
  final CalendarSettings settings;
  final ItemBuilders builders;
  final int readAhead;

  /// The kit theme the item form draws in, whose surface motion the
  /// workspace's snack bars run too.
  final CalendarKitThemeData formTheme;

  @override
  State<_WorkspaceScreen> createState() {
    return _WorkspaceScreenState();
  }
}

class _WorkspaceScreenState extends State<_WorkspaceScreen> {
  /// The API the workspace's store reads and writes through, kept so a
  /// [MockCalendarApi]'s overlap rule follows the workspace's settings
  /// ([_setApiOverlaps]). A mock is seeded around the device's today, as
  /// [initState] reads it before the workspace's controller is made.
  late final CalendarApi _api =
      widget.api ??
      MockCalendarApi.seeded(
        CalendarDates.dateOnly(widget.today ?? widget.clock().toLocal()),
      );

  /// The workspace's store, calendar controller, zones and settings, made
  /// in [initState] and disposed in [dispose].
  late final CalendarWorkspaceController<ItemPayload> _workspace;

  /// Whether the calendar shows Month, which the Scaffold's keyboard inset
  /// follows. Only a change of it builds this state again, so a pinch's
  /// zoom builds nothing here.
  bool _showsMonth = false;

  @override
  void initState() {
    super.initState();
    // The settings sheet lists the zones of the loaded database. A load
    // replaces the host's database and sets `tz.local` to UTC, so it runs
    // only where the host has loaded none.
    if (tz.timeZoneDatabase.locations.isEmpty) {
      tz_all.initializeTimeZones();
    }
    _setApiOverlaps(widget.settings);
    _workspace = CalendarWorkspaceController<ItemPayload>.caching(
      dataSource: CalendarApiSource(_api),
      readAhead: widget.readAhead,
      settings: widget.settings,
      editPolicyOf: _editPolicyOf,
      view: CalendarViewKind.agenda,
      // The store it makes has no zone, so the clock reads on the device's.
      selectedDay: CalendarDates.dateOnly(
        widget.today ?? CalendarDates.inZone(widget.clock()),
      ),
    );
    _workspace.addListener(_handleSettingsChange);
    _workspace.calendar.addListener(_handleCalendarChange);
  }

  /// The demo's edit policy of [settings] ([ItemEditPolicy.editPolicy]),
  /// which the calendar and the item form both read.
  static CalendarEditPolicy<ItemPayload> _editPolicyOf(
    CalendarSettings settings,
  ) {
    return settings.editPolicy;
  }

  /// Has a [MockCalendarApi] refuse overlapping items where [settings]
  /// forbid them, as their edit policy does, so the API and the calendar
  /// agree.
  void _setApiOverlaps(CalendarSettings settings) {
    final api = _api;
    if (api is MockCalendarApi) {
      api.allowsOverlaps = settings.allowsOverlaps;
    }
  }

  void _handleSettingsChange() {
    _setApiOverlaps(_workspace.settings);
  }

  void _handleCalendarChange() {
    final month = _workspace.calendar.view == CalendarViewKind.month;
    if (month != _showsMonth) {
      setState(() {
        _showsMonth = month;
      });
    }
  }

  @override
  void dispose() {
    // The workspace has let go of the controller by now: an element's
    // children unmount before it does.
    _workspace.dispose();
    super.dispose();
  }

  /// The add button's create, on the selected day in every view, once the
  /// day's items are read. The workspace says where the day has no slot
  /// left, as a past one under the history lock, or where its items could
  /// not be read.
  void _createFromButton() {
    _workspace.createOnSelectedDay();
  }

  @override
  Widget build(BuildContext context) {
    final builders = widget.builders;
    return Scaffold(
      // A form's keyboard leaves the month board's height, and so its
      // weeks, as they are; the form's dialog pads itself by the keyboard.
      resizeToAvoidBottomInset: !_showsMonth,
      appBar: AppBar(
        scrolledUnderElevation: 0.0,
        titleSpacing: 0.0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: "Back",
          onPressed: () {
            Navigator.maybePop(context);
          },
        ),
        title: const Text(
          "Lu Test Workspace",
          style: TextStyle(fontSize: 20.0, fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: "Add item",
        onPressed: _createFromButton,
        child: const Icon(Icons.add),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: CalendarWorkspace<ItemPayload>(
              controller: _workspace,
              delegate: itemFormDelegate,
              draftPayloadOf: newItemPayload,
              draftColor: newItemColor,
              draftKindsOf: itemKindsOf,
              entryStyleOf: harborEntryStyleOf,
              formTheme: widget.formTheme,
              blockBuilder: builders.block,
              chipBuilder: builders.chip,
              cardBuilder: builders.card,
              cardExtentOf: builders.cardExtent,
              loadingBuilder: builders.loading,
              failureBuilder: builders.failure,
              // Whatever the builders, a chip names its item's type.
              entryKindOf: harborEntryKind,
              clock: widget.clock,
              today: widget.today,
              bottomPadding: WorkspaceCalendarExample.addButtonRoom,
              settingsBarrierColor: Colors.black12,
            ),
          ),
        ],
      ),
    );
  }
}
