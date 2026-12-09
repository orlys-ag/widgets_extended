/// A calendar's settings sheet, [CalendarSettingsSheet], which
/// [showCalendarSettings] opens, and the six sections it composes, each a
/// public widget an app may place on its own: the time zone, with its
/// manage mode ([CalendarSettingsZoneSection]); the days shown and the
/// weekday a week starts on ([CalendarSettingsDaysSection]); the slot
/// length ([CalendarSettingsSlotSection]); the step length
/// ([CalendarSettingsStepSection]); the hours and their labels
/// ([CalendarSettingsHoursSection]); and whether entries may overlap
/// ([CalendarSettingsOverlapSection]).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:material_ui/material_ui.dart';

import '../../calendar/calendar.dart';
import '../../sliver_tree/sliver_tree.dart';
import '../foundation/calendar_kit_localizations.dart';
import '../foundation/calendar_kit_theme_data.dart';
import '../foundation/calendar_settings.dart';
import '../foundation/calendar_zone_managing_controller.dart';
import 'calendar_kit_theme.dart';

/// The key of the time zone section's chips of the zones the calendar can
/// read, which end with the Manage chip.
const ValueKey<String> zoneChoicesKey = ValueKey<String>("settings-zones");

/// The key of the time zone section's chip of the zone named [name], or
/// with the empty name the chip of the device's zone.
ValueKey<String> zoneChipKey(String name) {
  return ValueKey<String>("settings-zone-$name");
}

/// The key of the time zone section's Manage chip, the last of its zone
/// chips, that turns its manage mode on and off.
const ValueKey<String> manageZonesKey = ValueKey<String>(
  "settings-manage-zones",
);

/// The key of the manage mode's search field.
const ValueKey<String> zoneSearchKey = ValueKey<String>("settings-zone-search");

/// The key of the manage mode's list of the zones to add.
const ValueKey<String> zoneListKey = ValueKey<String>("settings-zone-list");

/// The key of the manage mode's row of the zone named [name].
ValueKey<String> zoneRowKey(String name) {
  return ValueKey<String>("settings-zone-row-$name");
}

/// The key of the days section's menu of the weekday a week starts on.
const ValueKey<String> weekStartKey = ValueKey<String>("settings-week-start");

/// The key of the days section's buttons of the weekdays the calendar
/// shows.
const ValueKey<String> shownDaysKey = ValueKey<String>("settings-shown-days");

/// The key of the hours section's slider.
const ValueKey<String> hoursSliderKey = ValueKey<String>("settings-hours");

/// The key of the hours section's AM/PM hour labels switch.
const ValueKey<String> hourLabelFormatKey = ValueKey<String>(
  "settings-hour-label-format",
);

/// The key of the slot section's buttons.
const ValueKey<String> slotLengthKey = ValueKey<String>("settings-slot-length");

/// The key of the step section's buttons.
const ValueKey<String> snapLengthKey = ValueKey<String>("settings-snap-length");

/// The key of the overlap section's switch that lets entries share time.
const ValueKey<String> allowsOverlapsKey = ValueKey<String>(
  "settings-allows-overlaps",
);

/// The key of the slot the time zone section shows its child in, outside
/// the manage mode, so its mode swap follows the mode alone whatever key
/// or type the child has.
const ValueKey<String> _childSlotKey = ValueKey<String>("settings-child");

/// The height of a row of the manage mode's list.
const double _zoneRowHeight = 56.0;

/// The hours section's value: [hours] in [format], each end as [strings]
/// write a time, joined by [kit]'s [CalendarKitLocalizations.hoursRange].
String _hoursLabel(
  CalendarDayHours hours,
  CalendarHourLabelFormat format,
  CalendarLocalizations strings,
  CalendarKitLocalizations kit,
) {
  return kit.hoursRange(
    strings.formatTime(hours.start, format),
    strings.formatTime(hours.end, format),
  );
}

/// The height the keyboard and the screen's top intrusions, such as a
/// status bar, leave a sheet under [context]. A sheet's route takes the
/// top intrusions out of its [MediaQuery], so they are read from its
/// view.
double _roomOf(BuildContext context) {
  final keyboard = MediaQuery.viewInsetsOf(context).bottom;
  final top = MediaQueryData.fromView(View.of(context)).padding.top;
  return MediaQuery.sizeOf(context).height - keyboard - top;
}

/// Opens [CalendarSettingsSheet] on [settings], the calendar's [zone],
/// null for the device's, and the zones of [zones], above the keyboard and
/// at most nine tenths of the height the keyboard and the screen's top
/// intrusions leave, scrolling past it, over a barrier of [barrierColor],
/// or where it is null the Material theme's
/// `BottomSheetThemeData.modalBarrierColor`, as [showModalBottomSheet]
/// takes it; a light one lets the calendar the changes apply to show
/// through. Each change applies at once, a setting through [onChanged] and a zone through [onZoneChanged],
/// so the calendar behind the sheet shows it while the sheet is open. The
/// zones show their offsets at [clock]'s reading. Where [offersDeviceZone]
/// is false, as over a store that refuses the device's zone
/// ([CalendarStore.allowsDeviceZone]), the sheet offers no device zone and
/// reports no null zone ([CalendarSettingsZoneSection.offersDeviceZone]).
/// Where [offersOverlapSection] is false, as for a calendar whose app fixes
/// whether entries may overlap, the sheet shows no overlap section
/// ([CalendarSettingsSheet.offersOverlapSection]).
///
/// The sheet's route comes in and leaves on the kit theme's
/// [CalendarKitThemeData.surfaceMotion], read from [context] as the route
/// opens; the sheet captures the themes above [context], a
/// [CalendarKitTheme] included. Completes when the sheet closes.
Future<void> showCalendarSettings(
  BuildContext context, {
  required CalendarSettings settings,
  required Location? zone,
  required CalendarZoneController zones,
  required DateTime Function() clock,
  required ValueChanged<CalendarSettings> onChanged,
  required ValueChanged<Location?> onZoneChanged,
  Color? barrierColor,
  bool offersDeviceZone = true,
  bool offersOverlapSection = true,
}) {
  return showCalendarKitSettingsRoute(
    context,
    theme: CalendarKitTheme.of(context),
    barrierColor: barrierColor,
    builder: (context) {
      return CalendarSettingsSheet(
        settings: settings,
        zone: zone,
        zones: zones,
        clock: clock,
        onChanged: onChanged,
        onZoneChanged: onZoneChanged,
        offersDeviceZone: offersDeviceZone,
        offersOverlapSection: offersOverlapSection,
      );
    },
  );
}

/// Opens the route [showCalendarSettings] shows its sheet in, a modal
/// bottom sheet with a drag handle that takes the height its content asks
/// for, over a barrier of [barrierColor], or where it is null the Material
/// theme's `BottomSheetThemeData.modalBarrierColor`, and builds [builder]
/// in it. The route comes in and leaves on [theme]'s
/// [CalendarKitThemeData.surfaceMotion], which the caller resolved; it
/// captures the themes above [context]. Completes when the sheet closes.
Future<void> showCalendarKitSettingsRoute(
  BuildContext context, {
  required CalendarKitThemeData theme,
  required Color? barrierColor,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    sheetAnimationStyle: theme.surfaceMotion,
    barrierColor: barrierColor,
    builder: builder,
  );
}

/// The sheet [showCalendarSettings] opens: its title over its time zone
/// section, whose settings mode shows, in this order, the days, slot, step,
/// hours and, where [offersOverlapSection], overlap sections, each 8 px
/// under the one before.
///
/// The title reads [CalendarKitLocalizations.settingsTitle], and while the
/// time zone section manages its zones
/// [CalendarKitLocalizations.zoneSelectionTitle]; the title and the
/// section's mode change in one frame, both reading one
/// [CalendarZoneManagingController] the sheet holds, and swap as the
/// section's modes do. The sheet rises above the keyboard, keeps to nine
/// tenths of the height the keyboard and the screen's top intrusions
/// leave, beside the drag handle its route draws, and scrolls past it.
///
/// It keeps the settings and the zone it was opened on, and each change a
/// section reports, reporting each new value once through [onChanged] or
/// [onZoneChanged].
class CalendarSettingsSheet extends StatefulWidget {
  /// A sheet that opens on [settings] and [zone].
  const CalendarSettingsSheet({
    super.key,
    required this.settings,
    required this.zone,
    required this.zones,
    required this.clock,
    required this.onChanged,
    required this.onZoneChanged,
    this.offersDeviceZone = true,
    this.offersOverlapSection = true,
  });

  /// The settings the sheet opens on. A rebuild that gives settings other
  /// than the last widget's shows them in place of those the user chose,
  /// as a host that corrects a reported change does; one that gives the
  /// same keeps the user's.
  final CalendarSettings settings;

  /// The zone the sheet opens on, the one whose clock the calendar reads;
  /// null for the device's. A rebuild that gives a zone of another name
  /// than the last widget's shows it in place of the one the user chose;
  /// one that gives the same keeps the user's.
  final Location? zone;

  /// The zones the user added, which the chips offer and the manage mode
  /// adds and removes: over a store that refuses the device's zone, the
  /// store's zone among them, so a chip marks the zone the calendar reads.
  final CalendarZoneController zones;

  /// Reads the time at which the zones show their offsets.
  final DateTime Function() clock;

  /// Reports each change of the settings, once per new value.
  final ValueChanged<CalendarSettings> onChanged;

  /// Reports each change of the zone, once per new zone, null for the
  /// device's; never null where [offersDeviceZone] is false.
  final ValueChanged<Location?> onZoneChanged;

  /// Whether the time zone section offers the device's zone, which its
  /// [CalendarSettingsZoneSection.offersDeviceZone] takes.
  final bool offersDeviceZone;

  /// Whether the sheet shows the overlap section
  /// ([CalendarSettingsOverlapSection]), true unless given. Without it the
  /// sheet reports no change of [CalendarSettings.allowsOverlaps].
  final bool offersOverlapSection;

  @override
  State<CalendarSettingsSheet> createState() {
    return _CalendarSettingsSheetState();
  }
}

class _CalendarSettingsSheetState extends State<CalendarSettingsSheet> {
  late CalendarSettings _settings = widget.settings;

  /// The chosen zone, null for the device's, which the chips mark.
  late Location? _zone = widget.zone;

  /// The time zone section's mode, which the title follows. A zone section
  /// recreated under this State opens in the mode it holds.
  late final CalendarZoneManagingController _managing;

  @override
  void initState() {
    super.initState();
    _managing = CalendarZoneManagingController()..addListener(_handleManaging);
  }

  @override
  void didUpdateWidget(CalendarSettingsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.settings != oldWidget.settings) {
      _settings = widget.settings;
    }
    if (widget.zone?.name != oldWidget.zone?.name) {
      _zone = widget.zone;
    }
  }

  @override
  void dispose() {
    _managing.removeListener(_handleManaging);
    _managing.dispose();
    super.dispose();
  }

  void _handleManaging() {
    setState(() {});
  }

  void _set(CalendarSettings settings) {
    if (settings == _settings) {
      return;
    }
    setState(() {
      _settings = settings;
    });
    widget.onChanged(settings);
  }

  void _setZone(Location? zone) {
    if (zone?.name == _zone?.name) {
      return;
    }
    setState(() {
      _zone = zone;
    });
    widget.onZoneChanged(zone);
  }

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final kit = CalendarKitLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.max(
            0.0,
            _roomOf(context) * 0.9 - kMinInteractiveDimension,
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24.0, 0.0, 24.0, 16.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildTitle(theme, kit),
                const SizedBox(height: 8.0),
                CalendarSettingsZoneSection(
                  zone: _zone,
                  zones: widget.zones,
                  clock: widget.clock,
                  onZoneChanged: _setZone,
                  controller: _managing,
                  offersDeviceZone: widget.offersDeviceZone,
                  child: Column(
                    key: const ValueKey<String>("settings-settings"),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const SizedBox(height: 8.0),
                      const SizedBox(height: 8.0),
                      CalendarSettingsDaysSection(
                        settings: _settings,
                        onChanged: _set,
                      ),
                      const SizedBox(height: 8.0),
                      CalendarSettingsSlotSection(
                        settings: _settings,
                        onChanged: _set,
                      ),
                      const SizedBox(height: 8.0),
                      CalendarSettingsStepSection(
                        settings: _settings,
                        onChanged: _set,
                      ),
                      const SizedBox(height: 8.0),
                      CalendarSettingsHoursSection(
                        settings: _settings,
                        onChanged: _set,
                      ),
                      if (widget.offersOverlapSection) ...<Widget>[
                        const SizedBox(height: 8.0),
                        CalendarSettingsOverlapSection(
                          settings: _settings,
                          onChanged: _set,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The sheet's title, swapping as the manage mode opens and closes.
  Widget _buildTitle(CalendarKitThemeData theme, CalendarKitLocalizations kit) {
    final managing = _managing.isManaging;
    final title = Align(
      key: ValueKey<String>(
        managing ? "settings-title-managing" : "settings-title-settings",
      ),
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        managing ? kit.zoneSelectionTitle : kit.settingsTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 20.0,
          fontWeight: FontWeight.w600,
          color: theme.text,
        ),
      ),
    );
    return SizedBox(height: 40.0, child: _Switched(child: title));
  }
}

/// The time zone section of a settings sheet: the chosen zone named with
/// its offset from UTC at [clock]'s reading, over a chip for the device's
/// zone, where [offersDeviceZone] is true, and one for each zone of
/// [zones], the chip of the chosen zone selected, and last a Manage chip,
/// drawn as a button, that turns the manage mode on and off. Under them it
/// shows [child], or in the manage mode a search field over a list of the
/// zones to add.
///
/// A tap on a chip of a zone other than [zone] reports it through
/// [onZoneChanged]. In the manage mode the Manage chip reads Done, and each
/// chip of [zones] holds a button that removes its zone, except, where
/// [offersDeviceZone] is false, the chip of the chosen zone; the button
/// grows in and out on the kit theme's [CalendarKitThemeData.quickMotion].
/// A removal of the chosen zone reports null, the device's zone, so a
/// section whose [offersDeviceZone] is false never reports null. The list
/// holds the
/// loaded zones ([CalendarDates.loadedZones]) that [zones] does not hold,
/// sorted by name, whose id or city holds the search text, ignoring case
/// and the text's outer spaces; a tap on a row adds its zone to [zones],
/// which takes the row out of the list and gives the zone a chip, and
/// leaves the mode on. The list is two fifths of the height the keyboard
/// and the screen's top intrusions leave, from two rows to 320 px tall,
/// and scrolls; each row shows its zone's city, id and offset. As a
/// keyboard comes, the search field scrolls to the top of the nearest
/// scroll view.
///
/// The manage mode is the [CalendarZoneManagingController.isManaging] of
/// [controller], or of a controller the section makes, opened where
/// [initiallyManaging]; each change of the mode is reported once through
/// [onManagingChanged], a mode the section opens in or takes from a new
/// controller excepted. The search field is one field, on one controller
/// and focus node, across every opening of the mode; closing the mode
/// clears it.
///
/// The chips resize, the list's rows enter and leave, and the modes swap
/// on the kit theme's [CalendarKitThemeData.standardMotion], the leaving
/// mode fading out over the motion's first half and the coming one in
/// over its second; at most one column of each mode is laid out in any
/// frame. Where the standard motion has no duration, as where the platform
/// asks for no animations, none of these motions runs.
class CalendarSettingsZoneSection extends StatefulWidget {
  /// A section of [zone] and [zones], asserting that it is not given both
  /// a [controller] and [initiallyManaging].
  const CalendarSettingsZoneSection({
    super.key,
    required this.zone,
    required this.zones,
    required this.clock,
    required this.onZoneChanged,
    this.controller,
    this.initiallyManaging = false,
    this.onManagingChanged,
    this.child = const SizedBox.shrink(),
    this.offersDeviceZone = true,
  }) : assert(
         controller == null || !initiallyManaging,
         "A section given a controller opens in the controller's mode.",
       );

  /// The chosen zone, the one whose clock the calendar reads; null for the
  /// device's.
  final Location? zone;

  /// The zones the user added, which the chips offer and the manage mode
  /// adds and removes: over a store that refuses the device's zone, the
  /// store's zone among them, so a chip marks the zone the calendar reads.
  final CalendarZoneController zones;

  /// Reads the time at which the zones show their offsets.
  final DateTime Function() clock;

  /// Reports a chip tap's zone where it is not [zone], and null where the
  /// chosen zone is removed, which [offersDeviceZone] false rules out.
  final ValueChanged<Location?> onZoneChanged;

  /// The manage mode, held by the host; the section makes its own where
  /// it is null, and disposes only one it made.
  final CalendarZoneManagingController? controller;

  /// Whether a section that makes its own controller opens in the manage
  /// mode.
  final bool initiallyManaging;

  /// Reports each change of the manage mode, once per change.
  final ValueChanged<bool>? onManagingChanged;

  /// What the section shows under its zone part outside the manage mode.
  /// It may change type or key from build to build, which replaces it at
  /// once.
  final Widget child;

  /// Whether the section offers the device's zone: true shows its chip
  /// first and lets the chosen zone's chip be removed, which reports null.
  /// False shows no device chip and gives the chosen zone's chip no remove
  /// button, so the section reports no null, as a store that refuses the
  /// device's zone asks ([CalendarStore.allowsDeviceZone]).
  final bool offersDeviceZone;

  @override
  State<CalendarSettingsZoneSection> createState() {
    return _CalendarSettingsZoneSectionState();
  }
}

class _CalendarSettingsZoneSectionState
    extends State<CalendarSettingsZoneSection> {
  late CalendarZoneManagingController _controller;

  /// The mode [_syncMode] last brought the section to.
  bool _managing = false;

  /// The manage mode's search text, and its field's focus.
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  /// The search field's place, which [_revealSearch] scrolls to.
  final GlobalKey _searchField = GlobalKey();

  /// The keyboard's height at the last build.
  double _keyboard = 0.0;

  /// The zones the manage mode offers, sorted by name, and beside each its
  /// id and its city in lower case, which the search reads; read when the
  /// mode first opens.
  List<Location>? _all;
  List<String> _idsLower = const <String>[];
  List<String> _citiesLower = const <String>[];

  /// The manage mode's rows: the zones of [_all] that
  /// [CalendarSettingsZoneSection.zones] does not hold and the search text
  /// matches.
  List<Location> _shown = const <Location>[];

  /// The kit theme the last [didChangeDependencies] resolved, whose
  /// standard motion the search reveal runs on.
  late CalendarKitThemeData _theme;

  /// The motion the manage mode's rows enter and leave with, built from
  /// [_theme]'s standard motion.
  late TreeAnimationStyle _rowMotion;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.controller ??
        CalendarZoneManagingController(isManaging: widget.initiallyManaging);
    _controller.addListener(_handleController);
    widget.zones.addListener(_handleZones);
    _syncMode();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _theme = CalendarKitTheme.of(context);
    final standard = _theme.standardMotion;
    _rowMotion = standard.duration == Duration.zero
        ? TreeAnimationStyle.disabled
        : TreeAnimationStyle.uniform(
            duration: standard.duration!,
            curve: standard.curve!,
          );
  }

  @override
  void didUpdateWidget(CalendarSettingsZoneSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _controller.removeListener(_handleController);
      if (oldWidget.controller == null) {
        _controller.dispose();
      }
      _controller =
          widget.controller ??
          CalendarZoneManagingController(isManaging: _managing);
      _controller.addListener(_handleController);
      _syncMode();
    }
    if (widget.zones != oldWidget.zones) {
      oldWidget.zones.removeListener(_handleZones);
      widget.zones.addListener(_handleZones);
      _handleZones();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleController);
    if (widget.controller == null) {
      _controller.dispose();
    }
    widget.zones.removeListener(_handleZones);
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Brings [_managing] to the controller's mode where they differ: an
  /// opening reads the zones on its first run and lists those to add, and
  /// a closing unfocuses and clears the search and empties the list.
  void _syncMode() {
    final managing = _controller.isManaging;
    if (managing == _managing) {
      return;
    }
    if (managing) {
      final all = _all ?? CalendarDates.loadedZones();
      if (_all == null) {
        _all = all;
        _idsLower = <String>[for (final zone in all) zone.name.toLowerCase()];
        _citiesLower = <String>[
          for (final zone in all) CalendarZonePanel.cityOf(zone).toLowerCase(),
        ];
      }
      _managing = true;
      _shown = _filtered();
    } else {
      _searchFocus.unfocus();
      _search.clear();
      _managing = false;
      _shown = const <Location>[];
    }
  }

  void _handleController() {
    if (_controller.isManaging == _managing) {
      return;
    }
    setState(_syncMode);
    widget.onManagingChanged?.call(_managing);
  }

  /// Rebuilds the chips and the manage mode's rows on the zones held.
  void _handleZones() {
    setState(() {
      if (_managing) {
        _shown = _filtered();
      }
    });
  }

  /// Chooses [zone], null for the device's, where it is not the chosen
  /// one.
  void _chooseZone(Location? zone) {
    if (zone?.name == widget.zone?.name) {
      return;
    }
    widget.onZoneChanged(zone);
  }

  /// Removes [zone] from [CalendarSettingsZoneSection.zones], then chooses
  /// the device's zone where [zone] was the chosen one.
  void _removeZone(Location zone) {
    widget.zones.remove(zone);
    if (widget.zone?.name == zone.name) {
      widget.onZoneChanged(null);
    }
  }

  void _handleQuery(String text) {
    setState(() {
      _shown = _filtered();
    });
  }

  void _clearQuery() {
    _search.clear();
    _handleQuery("");
  }

  /// The zones of [_all] that [CalendarSettingsZoneSection.zones] does not
  /// hold and whose id or city holds the search text, all of them for an
  /// empty text.
  List<Location> _filtered() {
    final all = _all ?? const <Location>[];
    final query = _search.text.trim().toLowerCase();
    return List<Location>.unmodifiable(<Location>[
      for (var index = 0; index < all.length; index++)
        if (!widget.zones.contains(all[index]) &&
            (query.isEmpty ||
                _idsLower[index].contains(query) ||
                _citiesLower[index].contains(query)))
          all[index],
    ]);
  }

  /// Scrolls the search field to the top of the nearest scroll view's
  /// view, or as near it as that scrolls, so the list under it fills the
  /// rest, on the standard motion, at once where it has no duration.
  void _revealSearch() {
    final field = _searchField.currentContext;
    if (!mounted || field == null) {
      return;
    }
    Scrollable.ensureVisible(
      field,
      duration: _theme.standardMotion.duration!,
      curve: _theme.standardMotion.curve!,
    );
  }

  /// The height of the manage mode's list: two fifths of the room the
  /// keyboard and the screen's top intrusions leave, from two rows to
  /// 320 px.
  double _listHeight(BuildContext context) {
    return clampDouble(_roomOf(context) * 0.4, 2 * _zoneRowHeight, 320.0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = _theme;
    final strings = CalendarLocalizations.of(context);
    final kit = CalendarKitLocalizations.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboard != _keyboard) {
      _keyboard = keyboard;
      // After the layout the new keyboard brings, and after the field's
      // own reveal of its caret, which runs first.
      if (_managing && _searchFocus.hasFocus) {
        WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
          _revealSearch();
        });
      }
    }
    final Widget swapped;
    if (_managing) {
      swapped = Column(
        key: const ValueKey<String>("settings-managing"),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 12.0),
          KeyedSubtree(key: _searchField, child: _buildSearch(strings, kit)),
          const SizedBox(height: 8.0),
          _buildZoneList(theme, strings, kit, _listHeight(context)),
        ],
      );
    } else {
      swapped = KeyedSubtree(key: _childSlotKey, child: widget.child);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildZonePart(theme, strings, kit),
        _Switched(child: swapped),
      ],
    );
  }

  /// The chosen zone and its offset over the chips, the last of them the
  /// Manage chip.
  Widget _buildZonePart(
    CalendarKitThemeData theme,
    CalendarLocalizations strings,
    CalendarKitLocalizations kit,
  ) {
    final chosen = widget.zone;
    final offset = CalendarDates.inZone(
      widget.clock(),
      zone: chosen,
    ).timeZoneOffset.inMinutes;
    final name = chosen == null
        ? kit.deviceZoneLabel
        : CalendarZonePanel.cityOf(chosen);
    final Widget chips = Wrap(
      key: zoneChoicesKey,
      spacing: 8.0,
      runSpacing: 4.0,
      children: <Widget>[
        for (final zone in <Location?>[
          if (widget.offersDeviceZone) null,
          ...widget.zones.zones,
        ])
          _buildZoneChip(theme, strings, kit, zone, chosen),
        _buildManageChip(theme, kit),
      ],
    );
    final standard = theme.standardMotion;
    return _Part(
      title: kit.zoneTitle,
      value: kit.zoneValue(name, strings.utcOffset(offset)),
      // An AnimatedSize takes no zero duration, as [_Switched] says.
      child: standard.duration == Duration.zero
          ? chips
          : AnimatedSize(
              duration: standard.duration!,
              curve: standard.curve!,
              alignment: Alignment.topCenter,
              child: chips,
            ),
    );
  }

  /// The Manage chip, which turns the manage mode on and off. It is drawn
  /// as a button rather than as a zone: borderless, its add icon and label
  /// in the theme's primary, and in the manage mode filled with that
  /// primary around a check icon and Done, where a chosen zone's chip is
  /// tinted. Its side is transparent rather than none: a chip given no side
  /// draws the theme's outline, and its [Ink] pads it by its shape's
  /// [ShapeBorder.dimensions], so a side as wide as the zone chips' keeps
  /// their height.
  Widget _buildManageChip(
    CalendarKitThemeData theme,
    CalendarKitLocalizations kit,
  ) {
    final foreground = _managing ? theme.onPrimary : theme.primary;
    return ActionChip(
      key: manageZonesKey,
      avatar: Icon(_managing ? Icons.check : Icons.add),
      label: Text(_managing ? kit.doneManagingLabel : kit.manageZonesLabel),
      labelStyle: TextStyle(color: foreground),
      iconTheme: IconThemeData(color: foreground),
      backgroundColor: _managing ? theme.primary : Colors.transparent,
      side: const BorderSide(color: Colors.transparent),
      tooltip: _managing ? kit.doneManagingTooltip : kit.manageZonesTooltip,
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onPressed: _managing ? _controller.close : _controller.open,
    );
  }

  /// The chip of [zone], or of the device's zone for null, selected where
  /// it is [chosen]; in the manage mode a zone's chip ends with a button
  /// that removes it, except the chosen zone's in a section that offers no
  /// device zone.
  Widget _buildZoneChip(
    CalendarKitThemeData theme,
    CalendarLocalizations strings,
    CalendarKitLocalizations kit,
    Location? zone,
    Location? chosen,
  ) {
    final name = zone == null
        ? kit.deviceZoneLabel
        : CalendarZonePanel.cityOf(zone);
    return InputChip(
      key: zoneChipKey(zone?.name ?? ""),
      label: Text(name),
      selected: zone?.name == chosen?.name,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: (selected) {
        _chooseZone(zone);
      },
      deleteIcon: const Icon(Icons.close, size: 18.0),
      deleteButtonTooltipMessage: strings.removeZoneTooltip(name),
      // The chip reads the durations alone, and grows and shrinks the
      // button on a curve of its own.
      chipAnimationStyle: ChipAnimationStyle(
        deleteDrawerAnimation: theme.quickMotion,
      ),
      onDeleted:
          zone == null ||
              !_managing ||
              (!widget.offersDeviceZone && zone.name == chosen?.name)
          ? null
          : () {
              _removeZone(zone);
            },
    );
  }

  /// The manage mode's search field. It reveals no more than its caret
  /// on its own, as [_revealSearch] places it as a keyboard comes.
  Widget _buildSearch(
    CalendarLocalizations strings,
    CalendarKitLocalizations kit,
  ) {
    return TextField(
      key: zoneSearchKey,
      controller: _search,
      focusNode: _searchFocus,
      onChanged: _handleQuery,
      textInputAction: TextInputAction.search,
      scrollPadding: EdgeInsets.zero,
      decoration: InputDecoration(
        isDense: true,
        hintText: strings.searchZonesHint,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                tooltip: kit.clearSearchTooltip,
                onPressed: _clearQuery,
              ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12.0)),
      ),
    );
  }

  /// The manage mode's list of [height]: a row for each of [_shown], or a
  /// message where there is none.
  Widget _buildZoneList(
    CalendarKitThemeData theme,
    CalendarLocalizations strings,
    CalendarKitLocalizations kit,
    double height,
  ) {
    final reading = widget.clock();
    final String? message;
    if (_all!.isEmpty) {
      message = strings.noZonesMessage;
    } else if (_shown.isEmpty) {
      message = kit.noZoneMatchesMessage;
    } else {
      message = null;
    }
    const radius = BorderRadius.all(Radius.circular(12.0));
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.outline),
        borderRadius: radius,
      ),
      child: ClipRRect(
        borderRadius: radius,
        // The rows' ink draws on this Material, so the list clips it.
        child: Material(
          type: MaterialType.transparency,
          child: SizedBox(
            key: zoneListKey,
            height: height,
            child: Stack(
              children: <Widget>[
                CustomScrollView(
                  slivers: <Widget>[
                    SyncedSliverTree<String, Location>.flat(
                      items: _shown,
                      keyOf: (zone) {
                        return zone.name;
                      },
                      parentOf: (zone) {
                        return null;
                      },
                      animationStyle: _rowMotion,
                      itemBuilder: (context, node) {
                        return _buildZoneRow(
                          theme,
                          strings,
                          kit,
                          node.item,
                          reading,
                        );
                      },
                    ),
                  ],
                ),
                if (message != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Text(
                        message,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.0,
                          color: theme.textSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The row of [zone]: an add mark, its city and id, and its offset at
  /// [reading]; a tap adds the zone to [CalendarSettingsZoneSection.zones].
  Widget _buildZoneRow(
    CalendarKitThemeData theme,
    CalendarLocalizations strings,
    CalendarKitLocalizations kit,
    Location zone,
    DateTime reading,
  ) {
    final city = CalendarZonePanel.cityOf(zone);
    final offset = strings.utcOffset(
      CalendarDates.inZone(reading, zone: zone).timeZoneOffset.inMinutes,
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: kit.addZoneLabel(city),
        child: InkWell(
          key: zoneRowKey(zone.name),
          onTap: () {
            widget.zones.add(zone);
          },
          child: SizedBox(
            height: _zoneRowHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12.0),
              child: Row(
                children: <Widget>[
                  Icon(Icons.add, size: 20.0, color: theme.primary),
                  const SizedBox(width: 12.0),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          city,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.0,
                            fontWeight: FontWeight.w500,
                            color: theme.text,
                          ),
                        ),
                        Text(
                          zone.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.0,
                            color: theme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  Text(
                    offset,
                    style: TextStyle(
                      fontSize: 13.0,
                      color: theme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The days section of a settings sheet: the weekdays the calendar shows
/// and the weekday a week starts on. Its title row ends with a menu of the
/// weekday a week starts on, which runs on the kit theme's
/// [CalendarKitThemeData.quickMotion], over a button for each weekday, in
/// the week's order, that shows or hides it, never hiding the last one
/// shown.
///
/// It reports through [onChanged] each change that leaves [settings]
/// unequal, and nothing for one that leaves them equal.
class CalendarSettingsDaysSection extends StatelessWidget {
  /// A section of [settings].
  const CalendarSettingsDaysSection({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  /// The settings the section shows.
  final CalendarSettings settings;

  /// Reports the settings a change gives, where they differ from
  /// [settings].
  final ValueChanged<CalendarSettings> onChanged;

  void _report(CalendarSettings changed) {
    if (changed != settings) {
      onChanged(changed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final strings = CalendarLocalizations.of(context);
    final kit = CalendarKitLocalizations.of(context);
    final weekdays = settings.weekdays;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Part(
          title: kit.daysShownTitle,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Flexible(
                child: Text(
                  kit.weekStartsOnLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _Part.labelStyleOf(theme),
                ),
              ),
              _WeekStartMenu(
                firstColumn: weekdays.firstColumn,
                onSelected: (column) {
                  _report(
                    settings.copyWith(weekdays: weekdays.startingOn(column)),
                  );
                },
              ),
            ],
          ),
          child: SegmentedButton<int>(
            key: shownDaysKey,
            expandedInsets: EdgeInsets.zero,
            multiSelectionEnabled: true,
            showSelectedIcon: false,
            style: _compactButtons,
            segments: <ButtonSegment<int>>[
              for (var offset = 0; offset < DateTime.daysPerWeek; offset++)
                ButtonSegment<int>(
                  value: weekdays.columnAt(offset),
                  label: Text(
                    strings.weekdayAbbreviation(weekdays.columnAt(offset) + 1),
                    style: const TextStyle(fontSize: 13.0),
                  ),
                ),
            ],
            selected: weekdays.columns.toSet(),
            onSelectionChanged: (selected) {
              _report(
                settings.copyWith(
                  weekdays: CalendarWeekdaySet.of(
                    selected,
                    firstColumn: weekdays.firstColumn,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The slot section of a settings sheet: a button for each of
/// [CalendarDates.slotMinuteChoices], choosing through
/// [CalendarSettings.withSlotMinutes], over a note on what a slot is.
///
/// It reports through [onChanged] each change that leaves [settings]
/// unequal.
class CalendarSettingsSlotSection extends StatelessWidget {
  /// A section of [settings].
  const CalendarSettingsSlotSection({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  /// The settings the section shows.
  final CalendarSettings settings;

  /// Reports the settings a change gives, where they differ from
  /// [settings].
  final ValueChanged<CalendarSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final kit = CalendarKitLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Part(
          title: kit.slotLengthTitle,
          child: SegmentedButton<int>(
            key: slotLengthKey,
            expandedInsets: EdgeInsets.zero,
            showSelectedIcon: false,
            style: _compactButtons,
            segments: <ButtonSegment<int>>[
              for (final minutes in CalendarDates.slotMinuteChoices)
                ButtonSegment<int>(
                  value: minutes,
                  label: Text(
                    kit.minuteChoice(minutes),
                    style: const TextStyle(fontSize: 13.0),
                  ),
                ),
            ],
            selected: <int>{settings.slotMinutes},
            onSelectionChanged: (selected) {
              final changed = settings.withSlotMinutes(selected.single);
              if (changed != settings) {
                onChanged(changed);
              }
            },
          ),
        ),
        const SizedBox(height: 4.0),
        _Note(kit.slotLengthNote),
      ],
    );
  }
}

/// The step section of a settings sheet: a button for each step length
/// that divides the slot length ([CalendarSettings.snapChoicesOf]), over a
/// note on what a step is.
///
/// It reports through [onChanged] each change that leaves [settings]
/// unequal.
class CalendarSettingsStepSection extends StatelessWidget {
  /// A section of [settings].
  const CalendarSettingsStepSection({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  /// The settings the section shows.
  final CalendarSettings settings;

  /// Reports the settings a change gives, where they differ from
  /// [settings].
  final ValueChanged<CalendarSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final kit = CalendarKitLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Part(
          title: kit.stepLengthTitle,
          child: SegmentedButton<int>(
            key: snapLengthKey,
            expandedInsets: EdgeInsets.zero,
            showSelectedIcon: false,
            style: _compactButtons,
            segments: <ButtonSegment<int>>[
              for (final minutes in CalendarSettings.snapChoicesOf(
                settings.slotMinutes,
              ))
                ButtonSegment<int>(
                  value: minutes,
                  label: Text(
                    kit.minuteChoice(minutes),
                    style: const TextStyle(fontSize: 13.0),
                  ),
                ),
            ],
            selected: <int>{settings.snapMinutes},
            onSelectionChanged: (selected) {
              final changed = settings.copyWith(snapMinutes: selected.single);
              if (changed != settings) {
                onChanged(changed);
              }
            },
          ),
        ),
        const SizedBox(height: 4.0),
        _Note(kit.stepLengthNote),
      ],
    );
  }
}

/// The hours section of a settings sheet: the hours, written as the hour
/// label format writes times, beside a switch for AM/PM hour labels, over
/// a range slider for the hours, in whole hours at least one apart, with
/// no labels over its thumbs, whose thumbs a screen reader hears as that
/// switch says. Its switch is three quarters of its Material size.
///
/// It reports through [onChanged] each change that leaves [settings]
/// unequal; a drag that keeps both thumbs in their whole hours, or brings
/// them less than an hour apart, reports nothing.
class CalendarSettingsHoursSection extends StatelessWidget {
  /// A section of [settings].
  const CalendarSettingsHoursSection({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  /// The settings the section shows.
  final CalendarSettings settings;

  /// Reports the settings a change gives, where they differ from
  /// [settings].
  final ValueChanged<CalendarSettings> onChanged;

  void _report(CalendarSettings changed) {
    if (changed != settings) {
      onChanged(changed);
    }
  }

  /// Whole hours from the slider's two thumbs. A pair less than an hour
  /// apart is dropped, which leaves both thumbs where they were.
  void _setHours(RangeValues values) {
    final start = values.start.round() * 60;
    final end = values.end.round() * 60;
    if (end - start < 60) {
      return;
    }
    _report(settings.copyWith(hours: CalendarDayHours(start, end)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = CalendarLocalizations.of(context);
    final kit = CalendarKitLocalizations.of(context);
    final hours = settings.hours;
    final format = settings.hourLabelFormat;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Part(
          title: kit.hoursTitle,
          value: _hoursLabel(hours, format, strings, kit),
          trailing: _LabeledSwitch(
            switchKey: hourLabelFormatKey,
            label: kit.twelveHourLabel,
            value: format == CalendarHourLabelFormat.twelveHour,
            onChanged: (twelveHour) {
              _report(
                settings.copyWith(
                  hourLabelFormat: twelveHour
                      ? CalendarHourLabelFormat.twelveHour
                      : CalendarHourLabelFormat.twentyFourHour,
                ),
              );
            },
          ),
          child: RangeSlider(
            key: hoursSliderKey,
            // Vertical padding alone replaces the room the slider keeps
            // beside its track for its thumbs' overlay, so its track starts
            // half a thumb in from the section's edge.
            padding: const EdgeInsets.symmetric(vertical: 6.0),
            values: RangeValues(hours.start / 60, hours.end / 60),
            max: 24.0,
            divisions: 24,
            semanticFormatterCallback: (value) {
              return strings.formatTime(value.round() * 60, format);
            },
            onChanged: _setHours,
          ),
        ),
      ],
    );
  }
}

/// The overlap section of a settings sheet: its title, in a section's
/// title style, with a small switch that lets entries overlap right after
/// it, which a tap on the title flips too, over a note on what that allows.
///
/// It reports through [onChanged] each change that leaves [settings]
/// unequal.
class CalendarSettingsOverlapSection extends StatelessWidget {
  /// A section of [settings].
  const CalendarSettingsOverlapSection({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  /// The settings the section shows.
  final CalendarSettings settings;

  /// Reports the settings a change gives, where they differ from
  /// [settings].
  final ValueChanged<CalendarSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final kit = CalendarKitLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: _Part.rowHeight,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _LabeledSwitch(
              switchKey: allowsOverlapsKey,
              label: kit.allowOverlapsTitle,
              labelStyle: _Part.titleStyleOf(theme),
              labelPadding: const EdgeInsetsDirectional.only(end: 8.0),
              value: settings.allowsOverlaps,
              onChanged: (allowsOverlaps) {
                final changed = settings.copyWith(
                  allowsOverlaps: allowsOverlaps,
                );
                if (changed != settings) {
                  onChanged(changed);
                }
              },
            ),
          ),
        ),
        _Note(kit.allowOverlapsNote),
      ],
    );
  }
}

/// The style of the compact rows' buttons, which keep to their text.
const ButtonStyle _compactButtons = ButtonStyle(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(EdgeInsets.zero),
);

/// [child] in place of the child before it, on the kit theme's standard
/// motion while its height follows: the child that leaves fades out over
/// the motion's first half and the one that comes fades in over its
/// second, each easing out. The child that leaves keeps to the height of
/// the one that comes, clipped. Of the children leaving at once, only the
/// newest of each key is laid out, so a quick run of swaps never lays out
/// one key's subtree twice. Where the standard motion has no duration, it
/// shows [child] alone, in place of the child before it at once.
class _Switched extends StatelessWidget {
  const _Switched({required this.child});

  /// The child shown, keyed apart from the one it replaces.
  final Widget child;

  /// Of [previous], the leaving children in the order they began to leave,
  /// the last of each key, in that order; [previous] itself where it holds
  /// fewer than two.
  static List<Widget> _newestOfEachKey(List<Widget> previous) {
    if (previous.length < 2) {
      return previous;
    }
    final seen = <Key?>{};
    final kept = <Widget>[];
    for (var index = previous.length - 1; index >= 0; index--) {
      if (seen.add(previous[index].key)) {
        kept.add(previous[index]);
      }
    }
    return kept.reversed.toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final standard = theme.standardMotion;
    // An AnimatedSize takes no zero duration: its render object would end
    // its controller inside its own layout, which may not mark it to lay
    // out again. So with no motion the child shows alone.
    if (standard.duration == Duration.zero) {
      return child;
    }
    return AnimatedSize(
      duration: standard.duration!,
      curve: standard.curve!,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: standard.duration!,
        // The leaving child runs its animation backwards, from 1 down to
        // 0, so the second half of its time is the first of the motion's,
        // and the reverse curve eases it out.
        switchInCurve: Interval(0.5, 1.0, curve: standard.curve!),
        switchOutCurve: Interval(0.5, 1.0, curve: theme.standardReverseCurve),
        // The switcher keeps a leaving entry for each swap until its
        // motion ends, so a quick run of swaps leaves two entries of one
        // key, holding one subtree's global keys; the newest is the one
        // whose fade the run left showing.
        layoutBuilder: (current, previous) {
          return Stack(
            alignment: Alignment.topCenter,
            children: <Widget>[
              for (final child in _newestOfEachKey(previous))
                Positioned(top: 0.0, left: 0.0, right: 0.0, child: child),
              ?current,
            ],
          );
        },
        child: child,
      ),
    );
  }
}

/// A part of the sheet's compact rows: a row of its [title], its [value]
/// when it has one, and its [trailing] control at the end when it has one,
/// over [child].
class _Part extends StatelessWidget {
  const _Part({
    required this.title,
    this.value,
    this.trailing,
    required this.child,
  });

  /// The height of a compact row.
  static const double rowHeight = 40.0;

  /// The style of a part's title in [theme].
  static TextStyle titleStyleOf(CalendarKitThemeData theme) {
    return TextStyle(
      fontSize: 14.0,
      fontWeight: FontWeight.w600,
      color: theme.text,
    );
  }

  /// The style of a control's label and of a part's value in [theme],
  /// regular even where it follows a title in the same text.
  static TextStyle labelStyleOf(CalendarKitThemeData theme) {
    return TextStyle(
      fontSize: 13.0,
      fontWeight: FontWeight.w400,
      color: theme.textSecondary,
    );
  }

  final String title;
  final String? value;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final value = this.value;
    final trailing = this.trailing;
    final titleStyle = titleStyleOf(theme);
    final labelStyle = labelStyleOf(theme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: rowHeight,
          // The trailing control takes its own width, up to three fifths of
          // the row, and the title and the value the rest, each ending its
          // text where its room runs out, so a narrow sheet does not
          // overflow.
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Row(
                children: <Widget>[
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: title,
                        style: titleStyle,
                        children: <InlineSpan>[
                          if (value != null) ...<InlineSpan>[
                            const WidgetSpan(child: SizedBox(width: 8.0)),
                            TextSpan(text: value, style: labelStyle),
                          ],
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (trailing != null) ...<Widget>[
                    const SizedBox(width: 8.0),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * 0.6,
                      ),
                      child: trailing,
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        child,
      ],
    );
  }
}

/// A switch three quarters of its Material size: it has no size of its
/// own to set, so its 52 by 40 box, with no padding and a shrink-wrapped
/// tap target, is scaled down, its layout and its taps with it.
class _SmallSwitch extends StatelessWidget {
  const _SmallSwitch({
    required this.switchKey,
    required this.value,
    required this.onChanged,
  });

  static const double _scale = 0.75;

  final Key switchKey;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 52.0 * _scale,
      height: 40.0 * _scale,
      child: FittedBox(
        child: Switch(
          key: switchKey,
          value: value,
          padding: EdgeInsets.zero,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// [label] before a small switch of [value], keyed [switchKey]: a screen
/// reader hears the two as one switch, and a tap on the label flips it as
/// a tap on the switch does. The label is in [labelStyle], a control's
/// label style ([_Part.labelStyleOf]) where it is null, with
/// [labelPadding] around it.
class _LabeledSwitch extends StatelessWidget {
  const _LabeledSwitch({
    required this.switchKey,
    required this.label,
    this.labelStyle,
    this.labelPadding = const EdgeInsets.symmetric(horizontal: 8.0),
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final String label;
  final TextStyle? labelStyle;
  final EdgeInsetsGeometry labelPadding;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(8.0),
        onTap: () {
          onChanged(!value);
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: Padding(
                padding: labelPadding,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle ?? _Part.labelStyleOf(theme),
                ),
              ),
            ),
            _SmallSwitch(
              switchKey: switchKey,
              value: value,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

/// The weekday a week starts on, in three letters, and a menu of the
/// weekdays' names that picks another, as the calendar header's menu picks
/// a view.
class _WeekStartMenu extends StatelessWidget {
  const _WeekStartMenu({required this.firstColumn, required this.onSelected});

  /// The [CalendarDates.weekdayColumn] of the weekday a week starts on.
  final int firstColumn;

  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    final kit = CalendarKitLocalizations.of(context);
    return PopupMenuButton<int>(
      key: weekStartKey,
      tooltip: kit.weekStartsOnLabel,
      popUpAnimationStyle: theme.quickMotion,
      initialValue: firstColumn,
      color: theme.surface,
      onSelected: onSelected,
      itemBuilder: (context) {
        return <PopupMenuEntry<int>>[
          for (var column = 0; column < DateTime.daysPerWeek; column++)
            PopupMenuItem<int>(
              value: column,
              child: Text(kit.weekdayName(column + 1)),
            ),
        ];
      },
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 8.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              CalendarLocalizations.of(
                context,
              ).weekdayAbbreviation(firstColumn + 1),
              style: _Part.titleStyleOf(theme),
            ),
            Icon(Icons.keyboard_arrow_down, size: 20.0, color: theme.text),
          ],
        ),
      ),
    );
  }
}

/// A note under a part, in the theme's muted text.
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = CalendarKitTheme.of(context);
    return Text(text, style: TextStyle(fontSize: 12.0, color: theme.textMuted));
  }
}
